//
//  Song.h
//  KaraokeCast
//
//  曲库歌曲模型，对应 SQLite songs 表。
//

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, SongFileKind) {
    SongFileKindVocal = 0, // 原唱
    SongFileKindInst = 1,  // 伴奏
};

extern NSString * const SongSourceLocal;   // iTunes/文件共享导入
extern NSString * const SongSourceOnline;  // 在线下载

@interface Song : NSObject

@property (nonatomic, assign) NSInteger songId;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *artist;
@property (nonatomic, copy) NSString *album;
@property (nonatomic, copy) NSString *pinyinAbbr;
@property (nonatomic, copy) NSString *vocalPath;   // 相对 Documents 的路径
@property (nonatomic, copy) NSString *instPath;
@property (nonatomic, copy) NSString *lrcPath;
@property (nonatomic, copy) NSString *coverPath;
@property (nonatomic, assign) NSTimeInterval duration;      // 秒
@property (nonatomic, assign) long long fileSize;           // 本地媒体文件总大小（字节）
@property (nonatomic, copy) NSString *fileMd5;              // 主文件 MD5（有原唱取原唱，否则取伴奏）
@property (nonatomic, copy) NSString *source;               // local / online
@property (nonatomic, assign) NSInteger playCount;
@property (nonatomic, strong) NSDate *lastPlayedAt;
@property (nonatomic, strong) NSDate *createdAt;

- (BOOL)hasVocal;
- (BOOL)hasInst;
- (BOOL)hasLyrics;
- (BOOL)hasCover;
- (NSString *)displayTitle;
- (NSString *)displayArtist;

- (NSString *)absoluteVocalPath;
- (NSString *)absoluteInstPath;
- (NSString *)absoluteLrcPath;
- (NSString *)absoluteCoverPath;

- (NSString *)relativePathForKind:(SongFileKind)kind;
- (NSString *)absolutePathForKind:(SongFileKind)kind;
- (BOOL)hasFileForKind:(SongFileKind)kind;

/// file_md5 / file_size 对应的文件：有原唱取原唱，否则取伴奏
- (NSString *)primaryRelativePath;
- (SongFileKind)primaryKind;
/// 投屏默认音轨：有伴奏用伴奏，否则用原唱
- (SongFileKind)defaultKind;

+ (NSString *)kindFolderName:(SongFileKind)kind;      // "vocal" / "inst"
+ (SongFileKind)kindFromFolderName:(NSString *)name;  // 未知默认原唱

@end
