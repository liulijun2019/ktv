//
//  MKVRemuxer.m
//  KaraokeCast
//

#import "MKVRemuxer.h"
#import "CrashLogger.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <math.h>

// ======================= 基础工具 =======================

typedef struct { uint8_t *data; size_t len, cap; } Buf;

static void bufInit(Buf *b) { b->data = NULL; b->len = 0; b->cap = 0; }
static void bufFree(Buf *b) { free(b->data); b->data = NULL; b->len = b->cap = 0; }
static void bufReserve(Buf *b, size_t extra) {
    if (b->len + extra <= b->cap) return;
    size_t cap = b->cap ? b->cap : 64;
    while (cap < b->len + extra) cap *= 2;
    b->data = (uint8_t *)realloc(b->data, cap);
    b->cap = cap;
}
static void bufAppend(Buf *b, const void *p, size_t n) { bufReserve(b, n); memcpy(b->data + b->len, p, n); b->len += n; }
static void bufU8(Buf *b, uint8_t v) { bufAppend(b, &v, 1); }
static void bufU16(Buf *b, uint16_t v) { uint8_t t[2] = { (uint8_t)(v >> 8), (uint8_t)v }; bufAppend(b, t, 2); }
static void bufU32(Buf *b, uint32_t v) { uint8_t t[4] = { (uint8_t)(v >> 24), (uint8_t)(v >> 16), (uint8_t)(v >> 8), (uint8_t)v }; bufAppend(b, t, 4); }
static void bufI32(Buf *b, int32_t v) { bufU32(b, (uint32_t)v); }
static void bufU64(Buf *b, uint64_t v) {
    uint8_t t[8];
    for (int i = 7; i >= 0; i--) { t[i] = (uint8_t)(v & 0xFF); v >>= 8; }
    bufAppend(b, t, 8);
}
static void bufFourCC(Buf *b, const char *cc) { bufAppend(b, cc, 4); }
static size_t bufBoxBegin(Buf *b, const char *type) {
    size_t pos = b->len;
    bufU32(b, 0);
    bufFourCC(b, type);
    return pos;
}
static void bufBoxEnd(Buf *b, size_t pos) {
    uint32_t size = (uint32_t)(b->len - pos);
    b->data[pos] = (uint8_t)(size >> 24);
    b->data[pos + 1] = (uint8_t)(size >> 16);
    b->data[pos + 2] = (uint8_t)(size >> 8);
    b->data[pos + 3] = (uint8_t)size;
}

typedef struct { void *data; size_t count, cap, elem; } Vec;
static void vecInit(Vec *v, size_t elem) { v->data = NULL; v->count = 0; v->cap = 0; v->elem = elem; }
static void vecFree(Vec *v) { free(v->data); v->data = NULL; v->count = 0; v->cap = 0; }
static void *vecPush(Vec *v) {
    if (v->count + 1 > v->cap) {
        size_t cap = v->cap ? v->cap * 2 : 16;
        v->data = realloc(v->data, cap * v->elem);
        v->cap = cap;
    }
    void *slot = (uint8_t *)v->data + v->count * v->elem;
    memset(slot, 0, v->elem);
    v->count++;
    return slot;
}

static uint64_t readUIntBE(const uint8_t *p, int n) {
    uint64_t v = 0;
    for (int i = 0; i < n; i++) v = (v << 8) | p[i];
    return v;
}

// ======================= EBML 读取 =======================

typedef struct {
    FILE *fp;
    int hasPending;
    uint32_t pendingId;
    int64_t pendingSize;
} EbmlReader;

static int ebmlReadId(FILE *fp, uint32_t *idOut) {
    uint8_t b0;
    if (fread(&b0, 1, 1, fp) != 1) return 0; // EOF
    int len = 1;
    uint8_t mask = 0x80;
    while (len <= 4 && !(b0 & mask)) { len++; mask >>= 1; }
    if (len > 4) return -1;
    uint8_t buf[4];
    buf[0] = b0;
    if (len > 1 && fread(buf + 1, 1, (size_t)(len - 1), fp) != (size_t)(len - 1)) return -1;
    *idOut = (uint32_t)readUIntBE(buf, len);
    return 1;
}

static int ebmlReadSize(FILE *fp, int64_t *sizeOut) {
    uint8_t b0;
    if (fread(&b0, 1, 1, fp) != 1) return 0;
    int len = 1;
    uint8_t mask = 0x80;
    while (len <= 8 && !(b0 & mask)) { len++; mask >>= 1; }
    if (len > 8) return -1;
    uint8_t buf[8];
    buf[0] = b0;
    if (len > 1 && fread(buf + 1, 1, (size_t)(len - 1), fp) != (size_t)(len - 1)) return -1;
    uint64_t v = (uint64_t)(buf[0] & (mask - 1));
    for (int i = 1; i < len; i++) v = (v << 8) | buf[i];
    uint64_t allOnes = (len >= 8) ? 0x00FFFFFFFFFFFFFFULL : ((1ULL << (7 * len)) - 1);
    *sizeOut = (v == allOnes) ? -1 : (int64_t)v;
    return 1;
}

static int ebmlNext(EbmlReader *r, uint32_t *idOut, int64_t *sizeOut) {
    if (r->hasPending) {
        *idOut = r->pendingId;
        *sizeOut = r->pendingSize;
        r->hasPending = 0;
        return 1;
    }
    uint32_t id = 0;
    int rc = ebmlReadId(r->fp, &id);
    if (rc <= 0) return rc;
    int64_t sz = 0;
    int rs = ebmlReadSize(r->fp, &sz);
    if (rs <= 0) return -1;
    *idOut = id;
    *sizeOut = sz;
    return 1;
}

static void ebmlPushBack(EbmlReader *r, uint32_t id, int64_t size) {
    r->hasPending = 1;
    r->pendingId = id;
    r->pendingSize = size;
}

static int readUIntElem(FILE *fp, int64_t size, uint64_t *val) {
    if (size < 1 || size > 8) return -1;
    uint8_t buf[8];
    if (fread(buf, 1, (size_t)size, fp) != (size_t)size) return -1;
    *val = readUIntBE(buf, (int)size);
    return 0;
}

static int readFloatElem(FILE *fp, int64_t size, double *val) {
    if (size == 4) {
        uint8_t b[4];
        if (fread(b, 1, 4, fp) != 4) return -1;
        uint32_t bits = (uint32_t)readUIntBE(b, 4);
        float f = 0.0f;
        memcpy(&f, &bits, 4);
        *val = (double)f;
        return 0;
    }
    if (size == 8) {
        uint8_t b[8];
        if (fread(b, 1, 8, fp) != 8) return -1;
        uint64_t bits = readUIntBE(b, 8);
        double d = 0.0;
        memcpy(&d, &bits, 8);
        *val = d;
        return 0;
    }
    return -1;
}

static int readStringElem(FILE *fp, int64_t size, char *out, size_t outCap) {
    if (size < 0 || size >= (int64_t)outCap) return -1;
    if (size > 0 && fread(out, 1, (size_t)size, fp) != (size_t)size) return -1;
    out[size] = '\0';
    return 0;
}

static void skipBytes(FILE *fp, int64_t size) {
    if (size > 0) {
        fseek(fp, (long)size, SEEK_CUR);
    }
}

// ======================= Matroska 结构 =======================

#define MAX_TRACKS 8

typedef struct {
    uint32_t number;
    int type; // 1 video, 2 audio
    char codec[64];
    uint8_t *codecPrivate;
    uint32_t codecPrivateSize;
    uint64_t defaultDurationNs;
    uint32_t width;
    uint32_t height;
    double sampleRate;
    uint32_t channels;
    int outIndex; // 0 = video(avc1), 1 = audio(mp4a), -1 = ignored
} MKVTrack;

typedef struct {
    int outTrack;
    int64_t ptsMs;
    uint64_t offset;
    uint32_t size;
    uint8_t key;
} OutSample;

#define ID_EBML        0x1A45DFA3
#define ID_SEGMENT     0x18538067
#define ID_SEEKHEAD    0x114D9B74
#define ID_INFO        0x1549A966
#define ID_TRACKS      0x1654AE6B
#define ID_CLUSTER     0x1F43B675
#define ID_CUES        0x1C53BB6B
#define ID_ATTACHMENTS 0x1941A469
#define ID_CHAPTERS    0x1043A770
#define ID_TAGS        0x1254C367

static int isClusterPeerId(uint32_t id) {
    return id == ID_CLUSTER || id == ID_CUES || id == ID_ATTACHMENTS || id == ID_CHAPTERS
        || id == ID_TAGS || id == ID_SEEKHEAD || id == ID_INFO || id == ID_TRACKS || id == ID_SEGMENT;
}

static int parseInfo(EbmlReader *r, int64_t size, uint64_t *timecodeScale) {
    FILE *fp = r->fp;
    long long end = (size >= 0) ? (ftell(fp) + size) : -1;
    while (size < 0 || ftell(fp) < end) {
        uint32_t id = 0;
        int64_t sz = 0;
        int rc = ebmlNext(r, &id, &sz);
        if (rc <= 0) return rc < 0 ? -1 : 0;
        if (id == 0x2AD7B1) {
            uint64_t v = 0;
            if (readUIntElem(fp, sz, &v) != 0) return -1;
            if (v > 0) *timecodeScale = v;
        } else if (id == 0x4489) {
            skipBytes(fp, sz);
        } else if (sz >= 0) {
            skipBytes(fp, sz);
        } else {
            return -1;
        }
    }
    return 0;
}

static int parseTrackEntry(EbmlReader *r, int64_t size, MKVTrack *ti) {
    FILE *fp = r->fp;
    long long end = (size >= 0) ? (ftell(fp) + size) : -1;
    while (size < 0 || ftell(fp) < end) {
        uint32_t id = 0;
        int64_t sz = 0;
        int rc = ebmlNext(r, &id, &sz);
        if (rc <= 0) return rc < 0 ? -1 : 0;
        if (id == 0xD7) {
            uint64_t v = 0;
            if (readUIntElem(fp, sz, &v) != 0) return -1;
            ti->number = (uint32_t)v;
        } else if (id == 0x83) {
            uint64_t v = 0;
            if (readUIntElem(fp, sz, &v) != 0) return -1;
            ti->type = (int)v;
        } else if (id == 0x86) {
            if (readStringElem(fp, sz, ti->codec, sizeof(ti->codec)) != 0) return -1;
        } else if (id == 0x63A2) {
            if (sz < 0 || sz > 65536) return -1;
            free(ti->codecPrivate);
            ti->codecPrivate = (uint8_t *)malloc((size_t)sz + 1);
            ti->codecPrivateSize = (uint32_t)sz;
            if (sz > 0 && fread(ti->codecPrivate, 1, (size_t)sz, fp) != (size_t)sz) return -1;
        } else if (id == 0x23E383) {
            uint64_t v = 0;
            if (readUIntElem(fp, sz, &v) != 0) return -1;
            ti->defaultDurationNs = v;
        } else if (id == 0xE0 || id == 0xE1) {
            int isVideo = (id == 0xE0);
            long long mend = (sz >= 0) ? (ftell(fp) + sz) : -1;
            while (sz < 0 || ftell(fp) < mend) {
                uint32_t cid = 0;
                int64_t csz = 0;
                int crc = ebmlNext(r, &cid, &csz);
                if (crc <= 0) return crc < 0 ? -1 : 0;
                if (isVideo && cid == 0xB0) {
                    uint64_t v = 0;
                    if (readUIntElem(fp, csz, &v) != 0) return -1;
                    ti->width = (uint32_t)v;
                } else if (isVideo && cid == 0xBA) {
                    uint64_t v = 0;
                    if (readUIntElem(fp, csz, &v) != 0) return -1;
                    ti->height = (uint32_t)v;
                } else if (!isVideo && cid == 0xB5) {
                    double d = 0.0;
                    if (readFloatElem(fp, csz, &d) != 0) return -1;
                    ti->sampleRate = d;
                } else if (!isVideo && cid == 0x9F) {
                    uint64_t v = 0;
                    if (readUIntElem(fp, csz, &v) != 0) return -1;
                    ti->channels = (uint32_t)v;
                } else if (csz >= 0) {
                    skipBytes(fp, csz);
                } else {
                    return -1;
                }
            }
        } else if (sz >= 0) {
            skipBytes(fp, sz);
        } else {
            return -1;
        }
    }
    return 0;
}

static int parseTracks(EbmlReader *r, int64_t size, Vec *tracks) {
    FILE *fp = r->fp;
    long long end = (size >= 0) ? (ftell(fp) + size) : -1;
    while (size < 0 || ftell(fp) < end) {
        uint32_t id = 0;
        int64_t sz = 0;
        int rc = ebmlNext(r, &id, &sz);
        if (rc <= 0) return rc < 0 ? -1 : 0;
        if (id == 0xAE) {
            if (tracks->count >= MAX_TRACKS) {
                skipBytes(fp, sz);
                continue;
            }
            MKVTrack ti;
            memset(&ti, 0, sizeof(ti));
            ti.outIndex = -1;
            if (parseTrackEntry(r, sz, &ti) != 0) {
                free(ti.codecPrivate);
                return -1;
            }
            ti.outIndex = -1;
            *(MKVTrack *)vecPush(tracks) = ti;
        } else if (sz >= 0) {
            skipBytes(fp, sz);
        } else {
            return -1;
        }
    }
    return 0;
}

/// 指定输出轨道：vid=首个 H.264 视频轨；audio=首个 AAC 音频轨
static void assignOutputTracks(Vec *tracks, int *hasUnsupportedVideo) {
    MKVTrack *ts = (MKVTrack *)tracks->data;
    int videoIdx = -1;
    int audioIdx = -1;
    for (size_t i = 0; i < tracks->count; i++) {
        ts[i].outIndex = -1;
        if (ts[i].type == 1) {
            if (strcmp(ts[i].codec, "V_MPEG4/ISO/AVC") == 0) {
                if (videoIdx < 0) videoIdx = (int)i;
            } else if (hasUnsupportedVideo) {
                *hasUnsupportedVideo = 1;
            }
        }
    }
    for (size_t i = 0; i < tracks->count; i++) {
        if (ts[i].type == 2 && strncmp(ts[i].codec, "A_AAC", 5) == 0) {
            if (audioIdx < 0) audioIdx = (int)i;
        }
    }
    if (videoIdx >= 0) ts[videoIdx].outIndex = 0;
    if (audioIdx >= 0) ts[audioIdx].outIndex = 1;
}

static int readVintMem(const uint8_t *p, uint32_t avail, int *lenOut, uint64_t *valOut) {
    if (avail == 0) return -1;
    uint8_t b0 = p[0];
    int len = 1;
    uint8_t mask = 0x80;
    while (len <= 8 && !(b0 & mask)) { len++; mask >>= 1; }
    if (len > 8 || (uint32_t)len > avail) return -1;
    uint64_t v = (uint64_t)(b0 & (mask - 1));
    for (int i = 1; i < len; i++) v = (v << 8) | p[i];
    *lenOut = len;
    *valOut = v;
    return 0;
}

static int readSignedVintMem(const uint8_t *p, uint32_t avail, int *lenOut, int64_t *valOut) {
    int len = 0;
    uint64_t v = 0;
    if (readVintMem(p, avail, &len, &v) != 0) return -1;
    uint64_t bias = (1ULL << (7 * len - 1)) - 1;
    *valOut = (int64_t)v - (int64_t)bias;
    *lenOut = len;
    return 0;
}

static MKVTrack *findTrackByNumber(Vec *tracks, uint32_t number) {
    MKVTrack *ts = (MKVTrack *)tracks->data;
    for (size_t i = 0; i < tracks->count; i++) {
        if (ts[i].number == number) return &ts[i];
    }
    return NULL;
}

/// 处理一个 SimpleBlock / Block 的数据区（已在 buf 中）
static int handleBlockData(const uint8_t *buf, uint32_t len, int isSimpleBlock, int groupKey,
                           uint64_t payloadFilePos, int64_t clusterTC, uint64_t timecodeScale,
                           Vec *tracks, Vec *samples) {
    if (len < 4) return 0;
    int tnLen = 0;
    uint64_t trackNumber = 0;
    if (readVintMem(buf, len, &tnLen, &trackNumber) != 0) return 0;
    uint32_t pos = (uint32_t)tnLen;
    if (pos + 3 > len) return 0;
    int16_t rel = (int16_t)(((uint16_t)buf[pos] << 8) | buf[pos + 1]);
    uint8_t flags = buf[pos + 2];
    pos += 3;

    MKVTrack *track = findTrackByNumber(tracks, (uint32_t)trackNumber);
    if (!track || track->outIndex < 0) {
        return 0; // 不关心的轨道
    }
    int isVideo = (track->outIndex == 0);
    uint8_t key = 0;
    if (isSimpleBlock) {
        key = (flags & 0x80) ? 1 : 0;
    } else {
        key = groupKey ? 1 : 0;
    }
    if (isVideo && !isSimpleBlock) {
        key = groupKey ? 1 : 0;
    }

    int laceType = flags & 0x06;
    uint32_t frameOffsets[64];
    uint32_t frameSizes[64];
    int frameCount = 0;

    if (laceType == 0) {
        if (pos >= len) return 0;
        frameOffsets[0] = pos;
        frameSizes[0] = len - pos;
        frameCount = 1;
    } else {
        if (pos >= len) return 0;
        int n = (int)buf[pos] + 1;
        pos++;
        if (n <= 0 || n > 64) return -1;
        uint32_t sizes[64];
        memset(sizes, 0, sizeof(sizes));
        if (laceType == 0x02) {
            // Xiph lacing
            for (int i = 0; i < n - 1; i++) {
                uint32_t sz = 0;
                int guard = 0;
                while (pos < len && guard < 1000000) {
                    uint8_t b = buf[pos++];
                    sz += b;
                    if (b != 255) break;
                    guard++;
                }
                sizes[i] = sz;
            }
        } else if (laceType == 0x04) {
            // 固定 lacing
            uint32_t remain = (pos <= len) ? (len - pos) : 0;
            if (n > 0) {
                uint32_t each = remain / (uint32_t)n;
                for (int i = 0; i < n; i++) sizes[i] = each;
            }
        } else if (laceType == 0x06) {
            // EBML lacing
            uint64_t firstSize = 0;
            int vl = 0;
            if (readVintMem(buf + pos, len - pos, &vl, &firstSize) != 0) return -1;
            pos += (uint32_t)vl;
            sizes[0] = (uint32_t)firstSize;
            int64_t prev = (int64_t)firstSize;
            for (int i = 1; i < n - 1; i++) {
                int64_t delta = 0;
                if (readSignedVintMem(buf + pos, len - pos, &vl, &delta) != 0) return -1;
                pos += (uint32_t)vl;
                prev += delta;
                if (prev < 0) prev = 0;
                sizes[i] = (uint32_t)prev;
            }
        } else {
            return -1;
        }
        uint32_t sum = 0;
        for (int i = 0; i < n - 1; i++) sum += sizes[i];
        if (pos + sum > len) {
            // 数据不足，丢弃这个 block
            return 0;
        }
        uint32_t off = pos;
        for (int i = 0; i < n; i++) {
            uint32_t sz = (i == n - 1) ? (len - pos - sum) : sizes[i];
            frameOffsets[i] = off;
            frameSizes[i] = sz;
            off += sz;
        }
        frameCount = n;
    }

    for (int k = 0; k < frameCount; k++) {
        if (frameSizes[k] == 0) continue;
        OutSample *s = (OutSample *)vecPush(samples);
        s->outTrack = track->outIndex;
        s->offset = payloadFilePos + frameOffsets[k];
        s->size = frameSizes[k];
        s->key = key;
        int64_t pts = ((int64_t)clusterTC + (int64_t)rel) * (int64_t)timecodeScale / 1000000;
        if (pts < 0) pts = 0;
        if (frameCount > 1 && track->defaultDurationNs > 0) {
            pts += (int64_t)k * (int64_t)(track->defaultDurationNs / 1000000ULL);
        }
        s->ptsMs = pts;
    }
    return 0;
}

/// 解析 BlockGroup：读取 Block（记录其在文件中的偏移），以有无 ReferenceBlock 判断关键帧
static int parseBlockGroup(EbmlReader *r, int64_t size, uint64_t timecodeScale, int64_t clusterTC,
                           Vec *tracks, Vec *samples, uint8_t **blockBuf, uint32_t *blockCap) {
    FILE *fp = r->fp;
    long long gEnd = ftell(fp) + size;
    long long blockFilePos = -1;
    uint32_t blockLen = 0;
    int hasRef = 0;
    while (ftell(fp) < gEnd) {
        uint32_t cid = 0;
        int64_t csz = 0;
        int crc = ebmlNext(r, &cid, &csz);
        if (crc <= 0) return crc < 0 ? -1 : 0;
        if (cid == 0xA1) {
            if (csz <= 0 || csz > 64 * 1024 * 1024) return -1;
            blockFilePos = ftell(fp);
            blockLen = (uint32_t)csz;
            if (blockLen > *blockCap) {
                *blockBuf = (uint8_t *)realloc(*blockBuf, blockLen);
                *blockCap = blockLen;
            }
            if (fread(*blockBuf, 1, blockLen, fp) != blockLen) return -1;
        } else if (cid == 0xFB) {
            hasRef = 1;
            skipBytes(fp, csz);
        } else if (csz >= 0) {
            skipBytes(fp, csz);
        } else {
            return -1;
        }
    }
    if (blockFilePos >= 0 && blockLen > 0) {
        return handleBlockData(*blockBuf, blockLen, 0, hasRef ? 0 : 1, (uint64_t)blockFilePos, clusterTC, timecodeScale, tracks, samples);
    }
    return 0;
}

static int parseClusterFixed(EbmlReader *r, int64_t size, uint64_t timecodeScale, Vec *tracks, Vec *samples,
                             uint8_t **blockBuf, uint32_t *blockCap) {
    FILE *fp = r->fp;
    int sizeKnown = (size >= 0);
    long long endPos = sizeKnown ? (ftell(fp) + size) : -1;
    int64_t clusterTC = 0;
    while (1) {
        if (sizeKnown) {
            if (ftell(fp) >= endPos) break;
        }
        uint32_t id = 0;
        int64_t sz = 0;
        int rc = ebmlNext(r, &id, &sz);
        if (rc == 0) break;
        if (rc < 0) return -1;
        if (!sizeKnown && isClusterPeerId(id)) {
            ebmlPushBack(r, id, sz);
            break;
        }
        if (id == 0xE7) {
            uint64_t v = 0;
            if (readUIntElem(fp, sz, &v) != 0) return -1;
            clusterTC = (int64_t)v;
        } else if (id == 0xA3) {
            if (sz <= 0) {
                if (sz < 0) return -1;
                continue;
            }
            if ((uint64_t)sz > *blockCap) {
                *blockBuf = (uint8_t *)realloc(*blockBuf, (size_t)sz);
                *blockCap = (uint32_t)sz;
            }
            long long payloadPos = ftell(fp);
            if (fread(*blockBuf, 1, (size_t)sz, fp) != (size_t)sz) return -1;
            if (handleBlockData(*blockBuf, (uint32_t)sz, 1, 0, (uint64_t)payloadPos, clusterTC, timecodeScale, tracks, samples) != 0) return -1;
        } else if (id == 0xA0) {
            if (sz < 0) return -1;
            if (parseBlockGroup(r, sz, timecodeScale, clusterTC, tracks, samples, blockBuf, blockCap) != 0) return -1;
        } else if (sz >= 0) {
            skipBytes(fp, sz);
        } else {
            return -1;
        }
    }
    return 0;
}

// ======================= MP4 写入 =======================

static void writeUnityMatrix(Buf *b) {
    bufU32(b, 0x00010000); bufU32(b, 0); bufU32(b, 0);
    bufU32(b, 0); bufU32(b, 0x00010000); bufU32(b, 0);
    bufU32(b, 0); bufU32(b, 0); bufU32(b, 0x40000000);
}

static void writeDescLen(Buf *b, uint32_t len) {
    if (len < 128) {
        bufU8(b, (uint8_t)len);
    } else {
        bufU8(b, (uint8_t)(0x80 | ((len >> 21) & 0x7F)));
        bufU8(b, (uint8_t)(0x80 | ((len >> 14) & 0x7F)));
        bufU8(b, (uint8_t)(0x80 | ((len >> 7) & 0x7F)));
        bufU8(b, (uint8_t)(len & 0x7F));
    }
}

static void writeEsds(Buf *b, const uint8_t *asc, uint32_t ascLen) {
    size_t boxPos = bufBoxBegin(b, "esds");
    bufU32(b, 0); // version + flags
    // DSI (tag 5)
    uint32_t dsiLen = 1 + (ascLen < 128 ? 1 : 4) + ascLen;
    // DecoderConfigDescriptor (tag 4)
    uint32_t dcdBody = 13 + dsiLen;
    uint32_t dcdLen = 1 + (dcdBody < 128 ? 1 : 4) + dcdBody;
    // SLConfigDescriptor (tag 6)
    uint32_t slLen = 3;
    // ES_Descriptor (tag 3)
    uint32_t esBody = 3 + dcdLen + slLen;
    bufU8(b, 0x03);
    writeDescLen(b, esBody);
    bufU16(b, 1);   // ES_ID
    bufU8(b, 0);    // flags
    bufU8(b, 0x04);
    writeDescLen(b, dcdBody);
    bufU8(b, 0x40); // objectTypeIndication: MPEG-4 Audio (AAC)
    bufU8(b, 0x15); // streamType: audio
    bufU8(b, 0); bufU8(b, 0); bufU8(b, 0); // bufferSizeDB
    bufU32(b, 128000); // maxBitrate
    bufU32(b, 128000); // avgBitrate
    bufU8(b, 0x05);
    writeDescLen(b, ascLen);
    if (ascLen > 0) bufAppend(b, asc, ascLen);
    bufU8(b, 0x06);
    writeDescLen(b, 1);
    bufU8(b, 0x02);
    bufBoxEnd(b, boxPos);
}

typedef struct { uint32_t count; uint32_t delta; } RunU32;
typedef struct { uint32_t count; int32_t offset; } RunI32;

static void writeRunStts(Buf *b, const uint32_t *durations, uint32_t n) {
    Vec runs;
    vecInit(&runs, sizeof(RunU32));
    for (uint32_t i = 0; i < n; i++) {
        RunU32 *last = runs.count > 0 ? &((RunU32 *)runs.data)[runs.count - 1] : NULL;
        if (last && last->delta == durations[i]) {
            last->count++;
        } else {
            RunU32 *r = (RunU32 *)vecPush(&runs);
            r->count = 1;
            r->delta = durations[i];
        }
    }
    size_t pos = bufBoxBegin(b, "stts");
    bufU32(b, 0);
    bufU32(b, (uint32_t)runs.count);
    RunU32 *rs = (RunU32 *)runs.data;
    for (size_t i = 0; i < runs.count; i++) {
        bufU32(b, rs[i].count);
        bufU32(b, rs[i].delta);
    }
    bufBoxEnd(b, pos);
    vecFree(&runs);
}

static void writeRunCtts(Buf *b, const int32_t *offsets, uint32_t n) {
    BOOL any = NO;
    for (uint32_t i = 0; i < n; i++) {
        if (offsets[i] != 0) { any = YES; break; }
    }
    if (!any) return;
    Vec runs;
    vecInit(&runs, sizeof(RunI32));
    for (uint32_t i = 0; i < n; i++) {
        RunI32 *last = runs.count > 0 ? &((RunI32 *)runs.data)[runs.count - 1] : NULL;
        if (last && last->offset == offsets[i]) {
            last->count++;
        } else {
            RunI32 *r = (RunI32 *)vecPush(&runs);
            r->count = 1;
            r->offset = offsets[i];
        }
    }
    size_t pos = bufBoxBegin(b, "ctts");
    bufU32(b, 0x01000000); // version 1 (signed offsets)
    bufU32(b, (uint32_t)runs.count);
    RunI32 *rs = (RunI32 *)runs.data;
    for (size_t i = 0; i < runs.count; i++) {
        bufU32(b, rs[i].count);
        bufI32(b, rs[i].offset);
    }
    bufBoxEnd(b, pos);
    vecFree(&runs);
}

static void writeStss(Buf *b, const uint8_t *keys, uint32_t n) {
    uint32_t keyCount = 0;
    for (uint32_t i = 0; i < n; i++) {
        if (keys[i]) keyCount++;
    }
    if (keyCount == n && n > 0) return; // 全部是关键帧 → 无需 stss
    size_t pos = bufBoxBegin(b, "stss");
    bufU32(b, 0);
    if (keyCount == 0) {
        // 没有标记关键帧：把第一帧当关键帧，否则 AVPlayer 无法起播
        bufU32(b, 1);
        bufU32(b, 1);
    } else {
        bufU32(b, keyCount);
        for (uint32_t i = 0; i < n; i++) {
            if (keys[i]) bufU32(b, i + 1);
        }
    }
    bufBoxEnd(b, pos);
}

static void writeStsc(Buf *b) {
    size_t pos = bufBoxBegin(b, "stsc");
    bufU32(b, 0);
    bufU32(b, 1);
    bufU32(b, 1); // first_chunk
    bufU32(b, 1); // samples_per_chunk = 1
    bufU32(b, 1); // sample_description_index
    bufBoxEnd(b, pos);
}

static void writeStsz(Buf *b, const uint32_t *sizes, uint32_t n) {
    size_t pos = bufBoxBegin(b, "stsz");
    bufU32(b, 0);
    bufU32(b, 0);
    bufU32(b, n);
    for (uint32_t i = 0; i < n; i++) bufU32(b, sizes[i]);
    bufBoxEnd(b, pos);
}

static void writeStco(Buf *b, const uint64_t *offsets, uint32_t n) {
    size_t pos = bufBoxBegin(b, "stco");
    bufU32(b, 0);
    bufU32(b, n);
    for (uint32_t i = 0; i < n; i++) bufU32(b, (uint32_t)offsets[i]);
    bufBoxEnd(b, pos);
}

static void writeTkhd(Buf *b, uint32_t trackId, uint32_t durationMs, BOOL isVideo, uint32_t width, uint32_t height, BOOL isAudio) {
    size_t pos = bufBoxBegin(b, "tkhd");
    bufU32(b, 0x00000007); // version 0, flags: enabled | in movie | in preview
    bufU32(b, 0); bufU32(b, 0);
    bufU32(b, trackId);
    bufU32(b, 0);
    bufU32(b, durationMs);
    bufU32(b, 0); bufU32(b, 0);
    bufU16(b, 0); // layer
    bufU16(b, 0); // alternate group
    bufU16(b, isAudio ? 0x0100 : 0); // volume
    bufU16(b, 0);
    writeUnityMatrix(b);
    bufU32(b, isVideo ? (width << 16) : 0);
    bufU32(b, isVideo ? (height << 16) : 0);
    bufBoxEnd(b, pos);
}

static void writeMdhd(Buf *b, uint32_t timescale, uint64_t duration) {
    size_t pos = bufBoxBegin(b, "mdhd");
    bufU32(b, 0);
    bufU32(b, 0); bufU32(b, 0);
    bufU32(b, timescale);
    bufU32(b, (uint32_t)duration);
    bufU16(b, 0x55C4); // 'und'
    bufU16(b, 0);
    bufBoxEnd(b, pos);
}

static void writeHdlr(Buf *b, const char *handlerType, const char *name) {
    size_t pos = bufBoxBegin(b, "hdlr");
    bufU32(b, 0);
    bufU32(b, 0);
    bufFourCC(b, handlerType);
    bufU32(b, 0); bufU32(b, 0); bufU32(b, 0);
    bufAppend(b, name, strlen(name) + 1);
    bufBoxEnd(b, pos);
}

static void writeDinf(Buf *b) {
    size_t dinf = bufBoxBegin(b, "dinf");
    size_t dref = bufBoxBegin(b, "dref");
    bufU32(b, 0);
    bufU32(b, 1);
    size_t url = bufBoxBegin(b, "url ");
    bufU32(b, 0x00000001); // flags: self-contained
    bufBoxEnd(b, url);
    bufBoxEnd(b, dref);
    bufBoxEnd(b, dinf);
}

static void writeVideoStbl(Buf *b, const MKVTrack *vt, uint32_t n,
                           const uint32_t *durations, const int32_t *cto, const uint32_t *sizes,
                           const uint64_t *chunkOffsets, const uint8_t *keys) {
    size_t stbl = bufBoxBegin(b, "stbl");
    // stsd
    size_t stsd = bufBoxBegin(b, "stsd");
    bufU32(b, 0);
    bufU32(b, 1);
    size_t avc1 = bufBoxBegin(b, "avc1");
    uint8_t zeros6[6] = {0};
    bufAppend(b, zeros6, 6);
    bufU16(b, 1); // data_reference_index
    bufU16(b, 0); // pre_defined
    bufU16(b, 0); // reserved
    bufU32(b, 0); bufU32(b, 0); bufU32(b, 0); // pre_defined[3]
    bufU16(b, (uint16_t)vt->width);
    bufU16(b, (uint16_t)vt->height);
    bufU32(b, 0x00480000); // horizresolution 72 dpi
    bufU32(b, 0x00480000);
    bufU32(b, 0); // reserved
    bufU16(b, 1); // frame_count
    uint8_t cname[32] = {0};
    bufAppend(b, cname, 32);
    bufU16(b, 0x0018); // depth
    bufU16(b, 0xFFFF); // pre_defined
    // avcC
    size_t avcC = bufBoxBegin(b, "avcC");
    if (vt->codecPrivate && vt->codecPrivateSize > 0) {
        bufAppend(b, vt->codecPrivate, vt->codecPrivateSize);
    }
    bufBoxEnd(b, avcC);
    bufBoxEnd(b, avc1);
    bufBoxEnd(b, stsd);

    writeRunStts(b, durations, n);
    writeRunCtts(b, cto, n);
    writeStss(b, keys, n);
    writeStsc(b);
    writeStsz(b, sizes, n);
    writeStco(b, chunkOffsets, n);
    bufBoxEnd(b, stbl);
}

static void writeAudioStbl(Buf *b, const MKVTrack *at, uint32_t n,
                           uint32_t aacFrameSamples, uint32_t timescale,
                           const uint32_t *sizes, const uint64_t *chunkOffsets) {
    size_t stbl = bufBoxBegin(b, "stbl");
    size_t stsd = bufBoxBegin(b, "stsd");
    bufU32(b, 0);
    bufU32(b, 1);
    size_t mp4a = bufBoxBegin(b, "mp4a");
    uint8_t zeros6[6] = {0};
    bufAppend(b, zeros6, 6);
    bufU16(b, 1); // data_reference_index
    bufU16(b, 0); // version
    bufU16(b, 0); // revision
    bufU32(b, 0); // vendor
    bufU16(b, (uint16_t)(at->channels > 0 ? at->channels : 2));
    bufU16(b, 16); // sample size
    bufU16(b, 0); // pre_defined
    bufU16(b, 0); // reserved
    uint32_t sr = timescale;
    if (sr > 0xFFFF) sr = 48000;
    bufU32(b, sr << 16);
    writeEsds(b, at->codecPrivate, at->codecPrivateSize);
    bufBoxEnd(b, mp4a);
    bufBoxEnd(b, stsd);

    // stts: n 帧，每帧 aacFrameSamples
    size_t stts = bufBoxBegin(b, "stts");
    bufU32(b, 0);
    bufU32(b, 1);
    bufU32(b, n);
    bufU32(b, aacFrameSamples);
    bufBoxEnd(b, stts);

    writeStsc(b);
    writeStsz(b, sizes, n);
    writeStco(b, chunkOffsets, n);
    bufBoxEnd(b, stbl);
}

// ======================= 主流程 =======================

static int cmpI64(const void *a, const void *b) {
    int64_t va = *(const int64_t *)a;
    int64_t vb = *(const int64_t *)b;
    return (va < vb) ? -1 : (va > vb ? 1 : 0);
}

@interface MKVRemuxer ()
+ (BOOL)performRemuxFrom:(FILE *)src toPath:(NSString *)tmpPath errorMessage:(NSString **)errOut;
+ (void)cleanupVideoArrays:(uint32_t *)durations cto:(int32_t *)cto keys:(uint8_t *)keys;
+ (void)freeTracks:(Vec *)tracks;
@end

@implementation MKVRemuxer

+ (NSError *)errorWithMessage:(NSString *)message {
    return [NSError errorWithDomain:@"KaraokeCastMKVRemuxer" code:-1
                           userInfo:@{NSLocalizedDescriptionKey: message ?: @"mkv 转换失败"}];
}

+ (BOOL)remuxMKVAtPath:(NSString *)mkvPath toMP4AtPath:(NSString *)mp4Path error:(NSError **)errorOut {
    if (mkvPath.length == 0 || mp4Path.length == 0) {
        if (errorOut) *errorOut = [self errorWithMessage:@"文件路径无效"];
        return NO;
    }
    FILE *src = fopen(mkvPath.UTF8String, "rb");
    if (!src) {
        if (errorOut) *errorOut = [self errorWithMessage:@"无法打开 mkv 源文件"];
        return NO;
    }
    NSString *tmpPath = [mp4Path stringByAppendingString:@".tmp"];
    NSString *errMsg = nil;
    BOOL ok = [self performRemuxFrom:src toPath:tmpPath errorMessage:&errMsg];
    fclose(src);
    if (!ok) {
        [[NSFileManager defaultManager] removeItemAtPath:tmpPath error:nil];
        if (errorOut) *errorOut = [self errorWithMessage:errMsg ?: @"mkv 转换失败"];
        return NO;
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm removeItemAtPath:mp4Path error:nil];
    NSError *moveErr = nil;
    if (![fm moveItemAtPath:tmpPath toPath:mp4Path error:&moveErr]) {
        [fm removeItemAtPath:tmpPath error:nil];
        if (errorOut) *errorOut = [self errorWithMessage:[NSString stringWithFormat:@"保存转换文件失败：%@", moveErr.localizedDescription ?: @""]];
        return NO;
    }
    return YES;
}

+ (BOOL)performRemuxFrom:(FILE *)src toPath:(NSString *)tmpPath errorMessage:(NSString **)errOut {
    [CrashLogger logStep:@"remux start"];
    // ---------- 第一遍：解析 EBML ----------
    EbmlReader r;
    memset(&r, 0, sizeof(r));
    r.fp = src;

    uint64_t timecodeScale = 1000000ULL;
    Vec tracks;
    Vec samples;
    vecInit(&tracks, sizeof(MKVTrack));
    vecInit(&samples, sizeof(OutSample));
    uint8_t *blockBuf = NULL;
    uint32_t blockCap = 0;
    int hasUnsupportedVideo = 0;
    int parseError = 0;

    uint32_t id = 0;
    int64_t sz = 0;
    int rc;
    while ((rc = ebmlNext(&r, &id, &sz)) > 0) {
        if (id == ID_EBML) {
            if (sz >= 0) skipBytes(src, sz);
            continue;
        }
        if (id == ID_SEGMENT) {
            continue; // Segment 的子元素紧随其后，继续按顺序读取
        }
        if (id == ID_INFO) {
            if (parseInfo(&r, sz, &timecodeScale) != 0) { parseError = 1; break; }
        } else if (id == ID_TRACKS) {
            if (parseTracks(&r, sz, &tracks) != 0) { parseError = 1; break; }
            hasUnsupportedVideo = 0;
            assignOutputTracks(&tracks, &hasUnsupportedVideo);
        } else if (id == ID_CLUSTER) {
            if (tracks.count == 0) {
                // 轨道信息还没读到（极少见）：无法处理
                parseError = 2;
                break;
            }
            if (parseClusterFixed(&r, sz, timecodeScale, &tracks, &samples, &blockBuf, &blockCap) != 0) {
                parseError = 1;
                break;
            }
        } else if (sz >= 0) {
            skipBytes(src, sz);
        } else {
            // 未知大小的其它元素：继续往下读子元素
        }
    }
    free(blockBuf);

    if (parseError == 1) {
        [CrashLogger logStep:[NSString stringWithFormat:@"remux parse failed (code %d) tracks=%lu samples=%lu", parseError, (unsigned long)tracks.count, (unsigned long)samples.count]];
        [self freeTracks:&tracks];
        vecFree(&samples);
        if (errOut) *errOut = @"mkv 文件结构解析失败（文件可能损坏）";
        return NO;
    }
    if (parseError == 2) {
        [CrashLogger logStep:@"remux parse failed: no tracks before cluster"];
        [self freeTracks:&tracks];
        vecFree(&samples);
        if (errOut) *errOut = @"mkv 轨道信息缺失";
        return NO;
    }
    {
        NSMutableString *desc = [NSMutableString string];
        for (size_t ti = 0; ti < tracks.count; ti++) {
            MKVTrack *t = &((MKVTrack *)tracks.data)[ti];
            [desc appendFormat:@"[track%u type=%d codec=%s out=%d]", t->number, t->type, t->codec, t->outIndex];
        }
        [CrashLogger logStep:[NSString stringWithFormat:@"remux parsed tracks=%lu samples=%lu %@", (unsigned long)tracks.count, (unsigned long)samples.count, desc]];
    }

    MKVTrack *vTrack = NULL;
    MKVTrack *aTrack = NULL;
    for (size_t i = 0; i < tracks.count; i++) {
        MKVTrack *t = &((MKVTrack *)tracks.data)[i];
        if (t->outIndex == 0) vTrack = t;
        if (t->outIndex == 1) aTrack = t;
    }
    if (!vTrack && !aTrack) {
        [self freeTracks:&tracks];
        vecFree(&samples);
        if (errOut) {
            *errOut = hasUnsupportedVideo
                ? @"mkv 视频编码不支持（仅支持 H.264 视频 + AAC 音频，如为 HEVC 请改用投屏电视）"
                : @"mkv 里没有找到可用的 H.264 视频或 AAC 音频轨";
        }
        return NO;
    }
    if (vTrack && (!vTrack->codecPrivate || vTrack->codecPrivateSize < 7 || vTrack->width == 0 || vTrack->height == 0)) {
        [self freeTracks:&tracks];
        vecFree(&samples);
        if (errOut) *errOut = @"mkv 视频参数缺失（avcC/宽高）";
        return NO;
    }
    if (aTrack && (!aTrack->codecPrivate || aTrack->codecPrivateSize < 2)) {
        [self freeTracks:&tracks];
        vecFree(&samples);
        if (errOut) *errOut = @"mkv 音频参数缺失（AudioSpecificConfig）";
        return NO;
    }
    if (aTrack && (aTrack->sampleRate < 8000.0 || aTrack->sampleRate > 192000.0)) {
        aTrack->sampleRate = 48000.0;
    }
    if (aTrack && aTrack->channels == 0) {
        aTrack->channels = 2;
    }

    // ---------- 统计样本 ----------
    OutSample *all = (OutSample *)samples.data;
    uint32_t videoCount = 0;
    uint32_t audioCount = 0;
    for (size_t i = 0; i < samples.count; i++) {
        if (all[i].outTrack == 0) videoCount++;
        else if (all[i].outTrack == 1) audioCount++;
    }
    if (videoCount == 0 && audioCount == 0) {
        [self freeTracks:&tracks];
        vecFree(&samples);
        if (errOut) *errOut = @"mkv 里没有可封装的音视频数据";
        return NO;
    }

    // 视频时间信息
    uint32_t *vDurations = NULL;
    int32_t *vCto = NULL;
    uint8_t *vKeys = NULL;
    int64_t lastVideoDts = -1;
    uint32_t videoDurationMs = 0;
    if (videoCount > 0) {
        int64_t *pts = (int64_t *)malloc(sizeof(int64_t) * videoCount);
        int64_t *dts = (int64_t *)malloc(sizeof(int64_t) * videoCount);
        vDurations = (uint32_t *)malloc(sizeof(uint32_t) * videoCount);
        vCto = (int32_t *)malloc(sizeof(int32_t) * videoCount);
        vKeys = (uint8_t *)malloc(sizeof(uint8_t) * videoCount);
        uint32_t vi = 0;
        for (size_t i = 0; i < samples.count; i++) {
            if (all[i].outTrack == 0) {
                pts[vi] = all[i].ptsMs;
                vKeys[vi] = all[i].key;
                vi++;
            }
        }
        BOOL monotonic = YES;
        for (uint32_t i = 1; i < videoCount; i++) {
            if (pts[i] < pts[i - 1]) { monotonic = NO; break; }
        }
        if (monotonic) {
            for (uint32_t i = 0; i < videoCount; i++) {
                dts[i] = pts[i];
                vCto[i] = 0;
            }
        } else {
            int64_t *sorted = (int64_t *)malloc(sizeof(int64_t) * videoCount);
            memcpy(sorted, pts, sizeof(int64_t) * videoCount);
            // 插入排序太慢；用 qsort
            qsort(sorted, videoCount, sizeof(int64_t), cmpI64);
            for (uint32_t i = 0; i < videoCount; i++) {
                dts[i] = sorted[i];
                int64_t delta = pts[i] - sorted[i];
                if (delta > 2147483647LL) delta = 2147483647LL;
                if (delta < -2147483647LL) delta = -2147483647LL;
                vCto[i] = (int32_t)delta;
            }
            free(sorted);
        }
        // 确保 dts 严格递增
        for (uint32_t i = 1; i < videoCount; i++) {
            if (dts[i] <= dts[i - 1]) {
                dts[i] = dts[i - 1] + 1;
            }
        }
        if (dts[0] < 0) {
            int64_t shift = -dts[0];
            for (uint32_t i = 0; i < videoCount; i++) dts[i] += shift;
        }
        uint32_t defaultDur = vTrack->defaultDurationNs > 0 ? (uint32_t)(vTrack->defaultDurationNs / 1000000ULL) : 33;
        if (defaultDur == 0) defaultDur = 33;
        for (uint32_t i = 0; i + 1 < videoCount; i++) {
            int64_t d = dts[i + 1] - dts[i];
            vDurations[i] = (d > 0 && d < 100000) ? (uint32_t)d : defaultDur;
        }
        vDurations[videoCount - 1] = defaultDur;
        lastVideoDts = dts[videoCount - 1];
        videoDurationMs = (uint32_t)(lastVideoDts + (int64_t)vDurations[videoCount - 1]);
        free(pts);
        free(dts);
    }

    // 音频时间信息（AAC 1024 采样/帧）
    uint32_t audioTimescale = 0;
    uint64_t audioDuration = 0;
    uint32_t audioFrameSamples = 1024;
    uint32_t audioDurationMs = 0;
    if (audioCount > 0) {
        audioTimescale = (uint32_t)llround(aTrack->sampleRate);
        if (audioTimescale == 0) audioTimescale = 48000;
        audioDuration = (uint64_t)audioCount * (uint64_t)audioFrameSamples;
        audioDurationMs = (uint32_t)((double)audioDuration * 1000.0 / (double)audioTimescale);
    }
    uint32_t movieDurationMs = videoDurationMs > audioDurationMs ? videoDurationMs : audioDurationMs;
    if (movieDurationMs == 0) movieDurationMs = 1000;

    // 轨道时长（电影时间刻度 1000）
    uint32_t vTrackDurationMs = videoDurationMs;
    uint32_t aTrackDurationMs = audioDurationMs;

    // ---------- 第二遍：写 mdat ----------
    FILE *out = fopen(tmpPath.UTF8String, "wb");
    if (!out) {
        [self cleanupVideoArrays:vDurations cto:vCto keys:vKeys];
        [self freeTracks:&tracks];
        vecFree(&samples);
        if (errOut) *errOut = @"无法创建 mp4 输出文件";
        return NO;
    }

    // ftyp
    Buf ftyp;
    bufInit(&ftyp);
    {
        size_t p = bufBoxBegin(&ftyp, "ftyp");
        bufFourCC(&ftyp, "isom");
        bufU32(&ftyp, 512);
        bufFourCC(&ftyp, "isom");
        bufFourCC(&ftyp, "iso2");
        bufFourCC(&ftyp, "avc1");
        bufFourCC(&ftyp, "mp41");
        bufBoxEnd(&ftyp, p);
    }
    fwrite(ftyp.data, 1, ftyp.len, out);
    bufFree(&ftyp);

    long long mdatStart = ftell(out);
    uint8_t mdatHdr[8] = { 0, 0, 0, 0, 'm', 'd', 'a', 't' };
    fwrite(mdatHdr, 1, 8, out);

    uint32_t *vSizes = videoCount > 0 ? (uint32_t *)malloc(sizeof(uint32_t) * videoCount) : NULL;
    uint64_t *vOffsets = videoCount > 0 ? (uint64_t *)malloc(sizeof(uint64_t) * videoCount) : NULL;
    uint32_t *aSizes = audioCount > 0 ? (uint32_t *)malloc(sizeof(uint32_t) * audioCount) : NULL;
    uint64_t *aOffsets = audioCount > 0 ? (uint64_t *)malloc(sizeof(uint64_t) * audioCount) : NULL;

    uint8_t *ioBuf = NULL;
    uint32_t ioCap = 0;
    uint32_t vi = 0, ai = 0;
    BOOL writeFail = NO;
    for (size_t i = 0; i < samples.count; i++) {
        OutSample *s = &all[i];
        if (s->outTrack != 0 && s->outTrack != 1) continue;
        if (s->size == 0) continue;
        if (s->size > ioCap) {
            ioBuf = (uint8_t *)realloc(ioBuf, s->size);
            ioCap = s->size;
        }
        if (fseek(src, (long)s->offset, SEEK_SET) != 0) { writeFail = YES; break; }
        if (fread(ioBuf, 1, s->size, src) != s->size) { writeFail = YES; break; }
        uint64_t pos = (uint64_t)ftell(out);
        if (fwrite(ioBuf, 1, s->size, out) != s->size) { writeFail = YES; break; }
        if (s->outTrack == 0) {
            if (vi < videoCount) {
                vSizes[vi] = s->size;
                vOffsets[vi] = pos;
                vi++;
            }
        } else {
            if (ai < audioCount) {
                aSizes[ai] = s->size;
                aOffsets[ai] = pos;
                ai++;
            }
        }
    }
    free(ioBuf);

    if (!writeFail) {
        // 修正 mdat 大小
        long long endPos = ftell(out);
        uint32_t mdatSize = (uint32_t)(endPos - mdatStart);
        fseek(out, mdatStart, SEEK_SET);
        uint8_t szb[4] = { (uint8_t)(mdatSize >> 24), (uint8_t)(mdatSize >> 16), (uint8_t)(mdatSize >> 8), (uint8_t)mdatSize };
        fwrite(szb, 1, 4, out);
        fseek(out, 0, SEEK_END);
    }
    (void)lastVideoDts;

    if (writeFail || vi != videoCount || ai != audioCount) {
        fclose(out);
        [[NSFileManager defaultManager] removeItemAtPath:tmpPath error:nil];
        free(vSizes); free(vOffsets); free(aSizes); free(aOffsets);
        [self cleanupVideoArrays:vDurations cto:vCto keys:vKeys];
        [self freeTracks:&tracks];
        vecFree(&samples);
        if (errOut) *errOut = @"写入 mp4 数据失败";
        return NO;
    }

    // ---------- 写 moov ----------
    Buf moov;
    bufInit(&moov);
    size_t moovPos = bufBoxBegin(&moov, "moov");

    // mvhd
    {
        size_t p = bufBoxBegin(&moov, "mvhd");
        bufU32(&moov, 0);
        bufU32(&moov, 0); bufU32(&moov, 0);
        bufU32(&moov, 1000); // timescale ms
        bufU32(&moov, movieDurationMs);
        bufU32(&moov, 0x00010000); // rate 1.0
        bufU16(&moov, 0x0100); // volume
        bufU16(&moov, 0);
        bufU32(&moov, 0); bufU32(&moov, 0);
        writeUnityMatrix(&moov);
        uint32_t trackCount = (videoCount > 0 ? 1 : 0) + (audioCount > 0 ? 1 : 0);
        uint32_t i = 0;
        for (; i < 6; i++) bufU32(&moov, 0);
        bufU32(&moov, trackCount + 1); // next_track_ID
        bufBoxEnd(&moov, p);
    }

    uint32_t nextTrackId = 1;
    if (videoCount > 0) {
        uint32_t tid = nextTrackId++;
        size_t trak = bufBoxBegin(&moov, "trak");
        writeTkhd(&moov, tid, vTrackDurationMs, YES, vTrack->width, vTrack->height, NO);
        size_t mdia = bufBoxBegin(&moov, "mdia");
        writeMdhd(&moov, 1000, (uint64_t)videoDurationMs);
        writeHdlr(&moov, "vide", "VideoHandler");
        size_t minf = bufBoxBegin(&moov, "minf");
        size_t vmhd = bufBoxBegin(&moov, "vmhd");
        bufU32(&moov, 0x00000001);
        bufU16(&moov, 0); bufU16(&moov, 0); bufU16(&moov, 0); bufU16(&moov, 0);
        bufBoxEnd(&moov, vmhd);
        writeDinf(&moov);
        writeVideoStbl(&moov, vTrack, videoCount, vDurations, vCto, vSizes, vOffsets, vKeys);
        bufBoxEnd(&moov, minf);
        bufBoxEnd(&moov, mdia);
        bufBoxEnd(&moov, trak);
    }
    if (audioCount > 0) {
        uint32_t tid = nextTrackId++;
        size_t trak = bufBoxBegin(&moov, "trak");
        writeTkhd(&moov, tid, aTrackDurationMs, NO, 0, 0, YES);
        size_t mdia = bufBoxBegin(&moov, "mdia");
        writeMdhd(&moov, audioTimescale, audioDuration);
        writeHdlr(&moov, "soun", "SoundHandler");
        size_t minf = bufBoxBegin(&moov, "minf");
        size_t smhd = bufBoxBegin(&moov, "smhd");
        bufU32(&moov, 0);
        bufU16(&moov, 0); bufU16(&moov, 0);
        bufBoxEnd(&moov, smhd);
        writeDinf(&moov);
        writeAudioStbl(&moov, aTrack, audioCount, audioFrameSamples, audioTimescale, aSizes, aOffsets);
        bufBoxEnd(&moov, minf);
        bufBoxEnd(&moov, mdia);
        bufBoxEnd(&moov, trak);
    }
    bufBoxEnd(&moov, moovPos);

    fwrite(moov.data, 1, moov.len, out);
    bufFree(&moov);
    fclose(out);
    [CrashLogger logStep:[NSString stringWithFormat:@"remux done video=%u audio=%u durationMs=%u", videoCount, audioCount, movieDurationMs]];

    free(vSizes); free(vOffsets); free(aSizes); free(aOffsets);
    [self cleanupVideoArrays:vDurations cto:vCto keys:vKeys];
    [self freeTracks:&tracks];
    vecFree(&samples);
    return YES;
}

+ (void)cleanupVideoArrays:(uint32_t *)durations cto:(int32_t *)cto keys:(uint8_t *)keys {
    free(durations);
    free(cto);
    free(keys);
}

+ (void)freeTracks:(Vec *)tracks {
    MKVTrack *ts = (MKVTrack *)tracks->data;
    for (size_t i = 0; i < tracks->count; i++) {
        free(ts[i].codecPrivate);
    }
    vecFree(tracks);
}

@end
