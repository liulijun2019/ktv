//
//  DatabaseManager.m
//  KaraokeCast
//

#import "DatabaseManager.h"
#import "AppPaths.h"
#import <sqlite3.h>

static NSString * const kSelectColumns =
    @"id,title,artist,album,pinyin_abbr,vocal_path,inst_path,lrc_path,cover_path,"
    @"duration,file_size,file_md5,source,play_count,last_played_at,created_at";

static NSString * const kSchemaSQL =
    @"CREATE TABLE IF NOT EXISTS songs ("
    @"  id INTEGER PRIMARY KEY AUTOINCREMENT,"
    @"  title TEXT NOT NULL,"
    @"  artist TEXT,"
    @"  album TEXT,"
    @"  pinyin_abbr TEXT,"
    @"  vocal_path TEXT,"
    @"  inst_path TEXT,"
    @"  lrc_path TEXT,"
    @"  cover_path TEXT,"
    @"  duration REAL,"
    @"  file_size INTEGER,"
    @"  file_md5 TEXT,"
    @"  source TEXT,"
    @"  play_count INTEGER DEFAULT 0,"
    @"  last_played_at TIMESTAMP,"
    @"  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP"
    @");";

static NSString * const kIndexSQL =
    @"CREATE INDEX IF NOT EXISTS idx_songs_pinyin ON songs(pinyin_abbr);"
    @"CREATE INDEX IF NOT EXISTS idx_songs_artist ON songs(artist);"
    @"CREATE INDEX IF NOT EXISTS idx_songs_last_played ON songs(last_played_at);";

static NSString * const kFTSCreateSQL =
    @"CREATE VIRTUAL TABLE IF NOT EXISTS songs_fts USING fts5("
    @"  songId UNINDEXED, title, artist, album, tokenize='unicode61'"
    @");";

@interface DatabaseManager () {
    sqlite3 *_db;
    dispatch_queue_t _queue;
    NSDateFormatter *_dateFormatter;
}
@property (nonatomic, readwrite) BOOL ftsAvailable;
@end

@implementation DatabaseManager

+ (instancetype)sharedManager {
    static DatabaseManager *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[DatabaseManager alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _queue = dispatch_queue_create("com.karaoke.db", DISPATCH_QUEUE_SERIAL);
        _dateFormatter = [[NSDateFormatter alloc] init];
        _dateFormatter.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
        _dateFormatter.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
        _dateFormatter.dateFormat = @"yyyy-MM-dd HH:mm:ss";
    }
    return self;
}

- (void)dealloc {
    if (_db) {
        sqlite3_close(_db);
        _db = NULL;
    }
}

#pragma mark - Open / Schema

- (BOOL)open {
    __block BOOL ok = NO;
    dispatch_sync(_queue, ^{
        ok = [self _openLocked];
    });
    return ok;
}

- (BOOL)_openLocked {
    if (_db) {
        return YES;
    }
    NSString *path = [[AppPaths documentsPath] stringByAppendingPathComponent:@"karaoke.db"];
    int rc = sqlite3_open_v2([path fileSystemRepresentation], &_db,
                             SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, NULL);
    if (rc != SQLITE_OK) {
        NSLog(@"[DB] open failed: %s", _db ? sqlite3_errmsg(_db) : "unknown");
        if (_db) {
            sqlite3_close(_db);
            _db = NULL;
        }
        return NO;
    }
    sqlite3_busy_timeout(_db, 3000);
    [self execSQL:@"PRAGMA journal_mode=WAL;"];
    [self execSQL:@"PRAGMA synchronous=NORMAL;"];

    if (![self execSQL:kSchemaSQL] || ![self execSQL:kIndexSQL]) {
        NSLog(@"[DB] create table failed: %s", sqlite3_errmsg(_db));
        return NO;
    }

    // FTS5 表：系统 SQLite 未启用 FTS5 时降级
    _ftsAvailable = [self execSQL:kFTSCreateSQL];
    if (_ftsAvailable) {
        // 修复可能缺失的 FTS 记录（例如某次写入中断）
        NSString *repair = @"INSERT INTO songs_fts(songId, title, artist, album) "
                            "SELECT id, COALESCE(title,''), COALESCE(artist,''), COALESCE(album,'') FROM songs "
                            "WHERE id NOT IN (SELECT songId FROM songs_fts);";
        sqlite3_exec(_db, [repair UTF8String], NULL, NULL, NULL);
    } else {
        NSLog(@"[DB] FTS5 unavailable, fallback to LIKE search");
    }
    return YES;
}

- (BOOL)execSQL:(NSString *)sql {
    if (!_db || sql.length == 0) {
        return NO;
    }
    char *errMsg = NULL;
    int rc = sqlite3_exec(_db, [sql UTF8String], NULL, NULL, &errMsg);
    if (rc != SQLITE_OK) {
        if (errMsg) {
            NSLog(@"[DB] SQL error: %s", errMsg);
            sqlite3_free(errMsg);
        }
        return NO;
    }
    return YES;
}

#pragma mark - Binding / Column helpers

static void bindText(sqlite3_stmt *stmt, int idx, NSString *text) {
    if (text.length == 0) {
        sqlite3_bind_null(stmt, idx);
    } else {
        sqlite3_bind_text(stmt, idx, [text UTF8String], -1, SQLITE_TRANSIENT);
    }
}

static void bindTextNotNull(sqlite3_stmt *stmt, int idx, NSString *text) {
    sqlite3_bind_text(stmt, idx, [(text ?: @"") UTF8String], -1, SQLITE_TRANSIENT);
}

static NSString *colText(sqlite3_stmt *stmt, int idx) {
    if (sqlite3_column_type(stmt, idx) == SQLITE_NULL) {
        return nil;
    }
    const unsigned char *text = sqlite3_column_text(stmt, idx);
    if (!text) {
        return nil;
    }
    return [NSString stringWithUTF8String:(const char *)text];
}

static NSString *colTextOrEmpty(sqlite3_stmt *stmt, int idx) {
    return colText(stmt, idx) ?: @"";
}

static NSString *escapeLike(NSString *keyword) {
    NSString *s = keyword ?: @"";
    s = [s stringByReplacingOccurrencesOfString:@"\\" withString:@"\\\\"];
    s = [s stringByReplacingOccurrencesOfString:@"%" withString:@"\\%"];
    s = [s stringByReplacingOccurrencesOfString:@"_" withString:@"\\_"];
    return s;
}

- (NSDate *)_dateFromColumn:(sqlite3_stmt *)stmt index:(int)idx {
    if (sqlite3_column_type(stmt, idx) == SQLITE_NULL) {
        return nil;
    }
    int type = sqlite3_column_type(stmt, idx);
    if (type == SQLITE_FLOAT || type == SQLITE_INTEGER) {
        double ts = sqlite3_column_double(stmt, idx);
        return ts > 0 ? [NSDate dateWithTimeIntervalSince1970:ts] : nil;
    }
    NSString *text = colText(stmt, idx);
    if (text.length == 0) {
        return nil;
    }
    NSDate *date = [_dateFormatter dateFromString:text];
    if (!date) {
        // 尝试纯数字字符串
        NSTimeInterval ts = [text doubleValue];
        if (ts > 0) {
            date = [NSDate dateWithTimeIntervalSince1970:ts];
        }
    }
    return date;
}

- (Song *)_songFromStatement:(sqlite3_stmt *)stmt {
    Song *song = [[Song alloc] init];
    song.songId = (NSInteger)sqlite3_column_int64(stmt, 0);
    song.title = colTextOrEmpty(stmt, 1);
    song.artist = colTextOrEmpty(stmt, 2);
    song.album = colTextOrEmpty(stmt, 3);
    song.pinyinAbbr = colTextOrEmpty(stmt, 4);
    song.vocalPath = colText(stmt, 5);
    song.instPath = colText(stmt, 6);
    song.lrcPath = colText(stmt, 7);
    song.coverPath = colText(stmt, 8);
    song.duration = sqlite3_column_double(stmt, 9);
    song.fileSize = sqlite3_column_int64(stmt, 10);
    song.fileMd5 = colText(stmt, 11);
    song.source = colTextOrEmpty(stmt, 12);
    song.playCount = (NSInteger)sqlite3_column_int64(stmt, 13);
    song.lastPlayedAt = [self _dateFromColumn:stmt index:14];
    song.createdAt = [self _dateFromColumn:stmt index:15];
    return song;
}

#pragma mark - CRUD

- (NSArray<Song *> *)allSongs {
    __block NSArray *result = nil;
    dispatch_sync(_queue, ^{
        result = [self _querySongsWithSQL:[NSString stringWithFormat:@"SELECT %@ FROM songs ORDER BY id ASC", kSelectColumns]
                               bindBlock:nil];
    });
    return result ?: @[];
}

- (Song *)songById:(NSInteger)songId {
    __block Song *result = nil;
    dispatch_sync(_queue, ^{
        NSString *sql = [NSString stringWithFormat:@"SELECT %@ FROM songs WHERE id = ? LIMIT 1", kSelectColumns];
        NSArray *songs = [self _querySongsWithSQL:sql bindBlock:^(sqlite3_stmt *stmt) {
            sqlite3_bind_int64(stmt, 1, songId);
        }];
        result = songs.firstObject;
    });
    return result;
}

- (Song *)songWithVocalPath:(NSString *)vocalPath instPath:(NSString *)instPath {
    if (vocalPath.length == 0 && instPath.length == 0) {
        return nil;
    }
    __block Song *result = nil;
    dispatch_sync(_queue, ^{
        NSString *sql = [NSString stringWithFormat:
                         @"SELECT %@ FROM songs WHERE (vocal_path IS NOT NULL AND vocal_path = ?) OR (inst_path IS NOT NULL AND inst_path = ?) ORDER BY id ASC LIMIT 1",
                         kSelectColumns];
        NSArray *songs = [self _querySongsWithSQL:sql bindBlock:^(sqlite3_stmt *stmt) {
            bindText(stmt, 1, vocalPath);
            bindText(stmt, 2, instPath);
        }];
        result = songs.firstObject;
    });
    return result;
}

- (Song *)songWithTitle:(NSString *)title artist:(NSString *)artist {
    if (title.length == 0) {
        return nil;
    }
    __block Song *result = nil;
    dispatch_sync(_queue, ^{
        NSString *sql = [NSString stringWithFormat:
                         @"SELECT %@ FROM songs WHERE title = ? AND COALESCE(artist,'') = ? ORDER BY id ASC LIMIT 1",
                         kSelectColumns];
        NSArray *songs = [self _querySongsWithSQL:sql bindBlock:^(sqlite3_stmt *stmt) {
            bindTextNotNull(stmt, 1, title);
            bindTextNotNull(stmt, 2, artist ?: @"");
        }];
        result = songs.firstObject;
    });
    return result;
}

- (BOOL)insertSong:(Song *)song {
    if (song.title.length == 0) {
        return NO;
    }
    __block BOOL ok = NO;
    dispatch_sync(_queue, ^{
        if (!self->_db) {
            return;
        }
        NSString *sql = @"INSERT INTO songs (title,artist,album,pinyin_abbr,vocal_path,inst_path,lrc_path,cover_path,"
                         "duration,file_size,file_md5,source,play_count,last_played_at,created_at) "
                         "VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?);";
        sqlite3_stmt *stmt = NULL;
        if (sqlite3_prepare_v2(self->_db, [sql UTF8String], -1, &stmt, NULL) != SQLITE_OK) {
            NSLog(@"[DB] insert prepare failed: %s", sqlite3_errmsg(self->_db));
            return;
        }
        bindTextNotNull(stmt, 1, song.title);
        bindText(stmt, 2, song.artist);
        bindText(stmt, 3, song.album);
        bindText(stmt, 4, song.pinyinAbbr);
        bindText(stmt, 5, song.vocalPath);
        bindText(stmt, 6, song.instPath);
        bindText(stmt, 7, song.lrcPath);
        bindText(stmt, 8, song.coverPath);
        sqlite3_bind_double(stmt, 9, song.duration);
        sqlite3_bind_int64(stmt, 10, song.fileSize);
        bindText(stmt, 11, song.fileMd5);
        bindText(stmt, 12, song.source.length > 0 ? song.source : SongSourceLocal);
        sqlite3_bind_int64(stmt, 13, song.playCount);
        if (song.lastPlayedAt) {
            sqlite3_bind_double(stmt, 14, [song.lastPlayedAt timeIntervalSince1970]);
        } else {
            sqlite3_bind_null(stmt, 14);
        }
        NSDate *created = song.createdAt ?: [NSDate date];
        sqlite3_bind_double(stmt, 15, [created timeIntervalSince1970]);
        if (sqlite3_step(stmt) == SQLITE_DONE) {
            song.songId = (NSInteger)sqlite3_last_insert_rowid(self->_db);
            song.createdAt = created;
            ok = YES;
        } else {
            NSLog(@"[DB] insert failed: %s", sqlite3_errmsg(self->_db));
        }
        sqlite3_finalize(stmt);
        if (ok) {
            [self _syncFTSLockedForSong:song];
        }
    });
    return ok;
}

- (BOOL)updateSong:(Song *)song {
    if (song.songId <= 0) {
        return NO;
    }
    __block BOOL ok = NO;
    dispatch_sync(_queue, ^{
        if (!self->_db) {
            return;
        }
        NSString *sql = @"UPDATE songs SET title=?, artist=?, album=?, pinyin_abbr=?, vocal_path=?, inst_path=?, "
                         "lrc_path=?, cover_path=?, duration=?, file_size=?, file_md5=?, source=?, play_count=?, "
                         "last_played_at=? WHERE id=?;";
        sqlite3_stmt *stmt = NULL;
        if (sqlite3_prepare_v2(self->_db, [sql UTF8String], -1, &stmt, NULL) != SQLITE_OK) {
            NSLog(@"[DB] update prepare failed: %s", sqlite3_errmsg(self->_db));
            return;
        }
        bindTextNotNull(stmt, 1, song.title);
        bindText(stmt, 2, song.artist);
        bindText(stmt, 3, song.album);
        bindText(stmt, 4, song.pinyinAbbr);
        bindText(stmt, 5, song.vocalPath);
        bindText(stmt, 6, song.instPath);
        bindText(stmt, 7, song.lrcPath);
        bindText(stmt, 8, song.coverPath);
        sqlite3_bind_double(stmt, 9, song.duration);
        sqlite3_bind_int64(stmt, 10, song.fileSize);
        bindText(stmt, 11, song.fileMd5);
        bindText(stmt, 12, song.source);
        sqlite3_bind_int64(stmt, 13, song.playCount);
        if (song.lastPlayedAt) {
            sqlite3_bind_double(stmt, 14, [song.lastPlayedAt timeIntervalSince1970]);
        } else {
            sqlite3_bind_null(stmt, 14);
        }
        sqlite3_bind_int64(stmt, 15, song.songId);
        if (sqlite3_step(stmt) == SQLITE_DONE) {
            ok = (sqlite3_changes(self->_db) > 0);
        } else {
            NSLog(@"[DB] update failed: %s", sqlite3_errmsg(self->_db));
        }
        sqlite3_finalize(stmt);
        if (ok) {
            [self _syncFTSLockedForSong:song];
        }
    });
    return ok;
}

- (BOOL)deleteSongById:(NSInteger)songId {
    __block BOOL ok = NO;
    dispatch_sync(_queue, ^{
        if (!self->_db) {
            return;
        }
        sqlite3_stmt *stmt = NULL;
        if (sqlite3_prepare_v2(self->_db, "DELETE FROM songs WHERE id = ?;", -1, &stmt, NULL) == SQLITE_OK) {
            sqlite3_bind_int64(stmt, 1, songId);
            ok = (sqlite3_step(stmt) == SQLITE_DONE);
            sqlite3_finalize(stmt);
        }
        if (self->_ftsAvailable) {
            sqlite3_stmt *ftsStmt = NULL;
            if (sqlite3_prepare_v2(self->_db, "DELETE FROM songs_fts WHERE songId = ?;", -1, &ftsStmt, NULL) == SQLITE_OK) {
                sqlite3_bind_int64(ftsStmt, 1, songId);
                sqlite3_step(ftsStmt);
                sqlite3_finalize(ftsStmt);
            }
        }
    });
    return ok;
}

- (BOOL)songExistsWithMD5:(NSString *)md5 {
    if (md5.length == 0) {
        return NO;
    }
    __block BOOL exists = NO;
    dispatch_sync(_queue, ^{
        if (!self->_db) return;
        sqlite3_stmt *stmt = NULL;
        if (sqlite3_prepare_v2(self->_db, "SELECT 1 FROM songs WHERE file_md5 = ? LIMIT 1;", -1, &stmt, NULL) == SQLITE_OK) {
            bindTextNotNull(stmt, 1, md5);
            if (sqlite3_step(stmt) == SQLITE_ROW) {
                exists = YES;
            }
            sqlite3_finalize(stmt);
        }
    });
    return exists;
}

- (void)_syncFTSLockedForSong:(Song *)song {
    if (!_ftsAvailable || !_db || song.songId <= 0) {
        return;
    }
    sqlite3_stmt *delStmt = NULL;
    if (sqlite3_prepare_v2(_db, "DELETE FROM songs_fts WHERE songId = ?;", -1, &delStmt, NULL) == SQLITE_OK) {
        sqlite3_bind_int64(delStmt, 1, song.songId);
        sqlite3_step(delStmt);
        sqlite3_finalize(delStmt);
    }
    sqlite3_stmt *insStmt = NULL;
    if (sqlite3_prepare_v2(_db, "INSERT INTO songs_fts(songId, title, artist, album) VALUES (?,?,?,?);", -1, &insStmt, NULL) == SQLITE_OK) {
        sqlite3_bind_int64(insStmt, 1, song.songId);
        bindTextNotNull(insStmt, 2, song.title);
        bindTextNotNull(insStmt, 3, song.artist);
        bindTextNotNull(insStmt, 4, song.album);
        sqlite3_step(insStmt);
        sqlite3_finalize(insStmt);
    }
}

#pragma mark - Query helper

- (NSArray<Song *> *)_querySongsWithSQL:(NSString *)sql bindBlock:(void (^)(sqlite3_stmt *stmt))bindBlock {
    NSMutableArray<Song *> *songs = [NSMutableArray array];
    if (!_db || sql.length == 0) {
        return songs;
    }
    sqlite3_stmt *stmt = NULL;
    if (sqlite3_prepare_v2(_db, [sql UTF8String], -1, &stmt, NULL) != SQLITE_OK) {
        NSLog(@"[DB] query prepare failed: %s | %@", sqlite3_errmsg(_db), sql);
        return songs;
    }
    if (bindBlock) {
        bindBlock(stmt);
    }
    while (sqlite3_step(stmt) == SQLITE_ROW) {
        @autoreleasepool {
            Song *song = [self _songFromStatement:stmt];
            if (song.songId > 0) {
                [songs addObject:song];
            }
        }
    }
    sqlite3_finalize(stmt);
    return songs;
}

#pragma mark - Play statistics

- (BOOL)recordPlayForSongId:(NSInteger)songId {
    __block BOOL ok = NO;
    dispatch_sync(_queue, ^{
        if (!self->_db) return;
        const char *sql = "UPDATE songs SET play_count = COALESCE(play_count,0) + 1, last_played_at = ? WHERE id = ?;";
        sqlite3_stmt *stmt = NULL;
        if (sqlite3_prepare_v2(self->_db, sql, -1, &stmt, NULL) == SQLITE_OK) {
            sqlite3_bind_double(stmt, 1, [[NSDate date] timeIntervalSince1970]);
            sqlite3_bind_int64(stmt, 2, songId);
            ok = (sqlite3_step(stmt) == SQLITE_DONE);
            sqlite3_finalize(stmt);
        }
    });
    return ok;
}

- (NSArray<Song *> *)recentSongsWithLimit:(NSInteger)limit {
    __block NSArray *result = nil;
    dispatch_sync(_queue, ^{
        NSString *sql = [NSString stringWithFormat:@"SELECT %@ FROM songs WHERE last_played_at IS NOT NULL ORDER BY last_played_at DESC LIMIT ?", kSelectColumns];
        result = [self _querySongsWithSQL:sql bindBlock:^(sqlite3_stmt *stmt) {
            sqlite3_bind_int64(stmt, 1, limit > 0 ? limit : 50);
        }];
    });
    return result ?: @[];
}

- (NSArray<Song *> *)frequentSongsWithLimit:(NSInteger)limit {
    __block NSArray *result = nil;
    dispatch_sync(_queue, ^{
        NSString *sql = [NSString stringWithFormat:@"SELECT %@ FROM songs WHERE COALESCE(play_count,0) > 0 ORDER BY play_count DESC, last_played_at DESC LIMIT ?", kSelectColumns];
        result = [self _querySongsWithSQL:sql bindBlock:^(sqlite3_stmt *stmt) {
            sqlite3_bind_int64(stmt, 1, limit > 0 ? limit : 50);
        }];
    });
    return result ?: @[];
}

#pragma mark - Search

- (NSString *)_ftsMatchExpressionForKeyword:(NSString *)keyword {
    NSArray *tokens = [keyword componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *token in tokens) {
        if (token.length == 0) {
            continue;
        }
        NSString *escaped = [token stringByReplacingOccurrencesOfString:@"\"" withString:@"\"\""];
        [parts addObject:[NSString stringWithFormat:@"\"%@\"*", escaped]];
    }
    return [parts componentsJoinedByString:@" "];
}

- (NSArray<Song *> *)searchFTSWithKeyword:(NSString *)keyword limit:(NSInteger)limit {
    NSString *match = [self _ftsMatchExpressionForKeyword:keyword ?: @""];
    if (match.length == 0) {
        return @[];
    }
    __block NSArray *result = nil;
    dispatch_sync(_queue, ^{
        if (!self->_db) return;
        NSInteger lim = limit > 0 ? limit : 50;
        if (self->_ftsAvailable) {
            // 需求文档 4.2.2：bm25 排序 + 前缀通配
            NSString *sql = [NSString stringWithFormat:
                             @"SELECT s.id,s.title,s.artist,s.album,s.pinyin_abbr,s.vocal_path,s.inst_path,s.lrc_path,s.cover_path,"
                             @"s.duration,s.file_size,s.file_md5,s.source,s.play_count,s.last_played_at,s.created_at, bm25(songs_fts) AS rank "
                             @"FROM songs s JOIN songs_fts ON s.id = CAST(songs_fts.songId AS INTEGER) "
                             @"WHERE songs_fts MATCH ? ORDER BY rank LIMIT ?;"];
            NSMutableArray *songs = [NSMutableArray array];
            sqlite3_stmt *stmt = NULL;
            if (sqlite3_prepare_v2(self->_db, [sql UTF8String], -1, &stmt, NULL) == SQLITE_OK) {
                bindTextNotNull(stmt, 1, match);
                sqlite3_bind_int64(stmt, 2, lim);
                while (sqlite3_step(stmt) == SQLITE_ROW) {
                    @autoreleasepool {
                        Song *song = [self _songFromStatement:stmt];
                        if (song.songId > 0) {
                            [songs addObject:song];
                        }
                    }
                }
                sqlite3_finalize(stmt);
            } else {
                NSLog(@"[DB] FTS query failed: %s", sqlite3_errmsg(self->_db));
            }
            result = songs;
        } else {
            // 无 FTS5：按词 LIKE 降级
            NSString *escaped = escapeLike(keyword ?: @"");
            NSString *pattern = [NSString stringWithFormat:@"%%%@%%", escaped];
            NSString *sql = [NSString stringWithFormat:
                             @"SELECT %@ FROM songs WHERE title LIKE ? ESCAPE '\\' OR artist LIKE ? ESCAPE '\\' OR album LIKE ? ESCAPE '\\' ORDER BY play_count DESC LIMIT ?;",
                             kSelectColumns];
            result = [self _querySongsWithSQL:sql bindBlock:^(sqlite3_stmt *stmt) {
                bindTextNotNull(stmt, 1, pattern);
                bindTextNotNull(stmt, 2, pattern);
                bindTextNotNull(stmt, 3, pattern);
                sqlite3_bind_int64(stmt, 4, lim);
            }];
        }
    });
    return result ?: @[];
}

- (NSArray<Song *> *)searchPinyinPrefix:(NSString *)prefix limit:(NSInteger)limit {
    if (prefix.length == 0) {
        return @[];
    }
    __block NSArray *result = nil;
    dispatch_sync(_queue, ^{
        NSString *pattern = [NSString stringWithFormat:@"%@%%", escapeLike([prefix lowercaseString])];
        NSString *sql = [NSString stringWithFormat:
                         @"SELECT %@ FROM songs WHERE pinyin_abbr LIKE ? ESCAPE '\\' AND pinyin_abbr != '' ORDER BY play_count DESC, id ASC LIMIT ?;",
                         kSelectColumns];
        result = [self _querySongsWithSQL:sql bindBlock:^(sqlite3_stmt *stmt) {
            bindTextNotNull(stmt, 1, pattern);
            sqlite3_bind_int64(stmt, 2, limit > 0 ? limit : 50);
        }];
    });
    return result ?: @[];
}

- (NSArray<Song *> *)searchLikeKeyword:(NSString *)keyword limit:(NSInteger)limit {
    if (keyword.length == 0) {
        return @[];
    }
    __block NSArray *result = nil;
    dispatch_sync(_queue, ^{
        NSString *pattern = [NSString stringWithFormat:@"%%%@%%", escapeLike(keyword)];
        NSString *sql = [NSString stringWithFormat:
                         @"SELECT %@ FROM songs WHERE title LIKE ? ESCAPE '\\' OR artist LIKE ? ESCAPE '\\' OR album LIKE ? ESCAPE '\\' "
                         @"ORDER BY play_count DESC, id ASC LIMIT ?;",
                         kSelectColumns];
        result = [self _querySongsWithSQL:sql bindBlock:^(sqlite3_stmt *stmt) {
            bindTextNotNull(stmt, 1, pattern);
            bindTextNotNull(stmt, 2, pattern);
            bindTextNotNull(stmt, 3, pattern);
            sqlite3_bind_int64(stmt, 4, limit > 0 ? limit : 50);
        }];
    });
    return result ?: @[];
}

#pragma mark - Filters

- (NSArray<NSDictionary *> *)artistsWithCounts {
    __block NSArray *result = nil;
    dispatch_sync(_queue, ^{
        NSMutableArray *list = [NSMutableArray array];
        if (!self->_db) return;
        const char *sql = "SELECT artist, COUNT(*) AS cnt FROM songs WHERE artist IS NOT NULL AND artist != '' GROUP BY artist ORDER BY artist COLLATE NOCASE ASC;";
        sqlite3_stmt *stmt = NULL;
        if (sqlite3_prepare_v2(self->_db, sql, -1, &stmt, NULL) == SQLITE_OK) {
            while (sqlite3_step(stmt) == SQLITE_ROW) {
                NSString *artist = colTextOrEmpty(stmt, 0);
                NSInteger count = (NSInteger)sqlite3_column_int64(stmt, 1);
                if (artist.length > 0) {
                    [list addObject:@{@"artist": artist, @"count": @(count)}];
                }
            }
            sqlite3_finalize(stmt);
        }
        result = list;
    });
    return result ?: @[];
}

- (NSArray<Song *> *)songsByArtist:(NSString *)artist {
    __block NSArray *result = nil;
    dispatch_sync(_queue, ^{
        NSString *sql = [NSString stringWithFormat:@"SELECT %@ FROM songs WHERE artist = ? ORDER BY title COLLATE NOCASE ASC;", kSelectColumns];
        result = [self _querySongsWithSQL:sql bindBlock:^(sqlite3_stmt *stmt) {
            bindTextNotNull(stmt, 1, artist ?: @"");
        }];
    });
    return result ?: @[];
}

#pragma mark - Cache eviction

- (NSArray<Song *> *)onlineSongsByLeastRecentlyPlayed {
    __block NSArray *result = nil;
    dispatch_sync(_queue, ^{
        NSString *sql = [NSString stringWithFormat:
                         @"SELECT %@ FROM songs WHERE source = ? ORDER BY COALESCE(last_played_at, created_at) ASC, id ASC;",
                         kSelectColumns];
        result = [self _querySongsWithSQL:sql bindBlock:^(sqlite3_stmt *stmt) {
            bindTextNotNull(stmt, 1, SongSourceOnline);
        }];
    });
    return result ?: @[];
}

@end
