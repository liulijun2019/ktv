//
//  OnlineSearchService.m
//  KaraokeCast
//

#import "OnlineSearchService.h"
#import "APISourceManager.h"
#import "OnlineAdapters.h"

@interface OnlineSearchService ()
@property (nonatomic, assign) NSInteger generation;
@property (nonatomic, strong) NSURLSessionDataTask *currentTask;
@end

@implementation OnlineSearchService

+ (instancetype)sharedService {
    static OnlineSearchService *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[OnlineSearchService alloc] init];
    });
    return instance;
}

+ (id<OnlineSourceAdapter>)adapterForType:(NSString *)type {
    if ([type isEqualToString:APISourceTypeKuwo]) {
        return KCKuwoAdapterCreate();
    }
    if ([type isEqualToString:APISourceTypeKugouMV]) {
        return KCKugouMVAdapterCreate();
    }
    if ([type isEqualToString:APISourceTypeNetease]) {
        return KCNeteaseAdapterCreate();
    }
    return nil;
}

- (void)cancelCurrentSearch {
    self.generation++;
    [self.currentTask cancel];
    self.currentTask = nil;
}

- (void)searchKeyword:(NSString *)keyword videoOnly:(BOOL)videoOnly count:(NSInteger)count completion:(OnlineSearchCompletion)completion {
    NSString *trimmed = [keyword stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) {
        if (completion) {
            completion(@[], nil, nil);
        }
        return;
    }
    [self cancelCurrentSearch];
    NSInteger gen = self.generation;

    NSArray<APISource *> *sources = [[APISourceManager sharedManager] enabledSourcesForVideo:videoOnly];
    if (sources.count == 0) {
        if (completion) {
            NSString *msg = videoOnly
                ? @"没有已启用的视频源，请到「设置 → API 源管理」中启用"
                : @"没有已启用的音频源，请到「设置 → API 源管理」中启用";
            completion(nil, nil, OnlineMakeError(msg));
        }
        return;
    }
    [self trySources:sources index:0 keyword:trimmed count:(count > 0 ? count : 20) generation:gen anySucceeded:NO lastError:nil completion:completion];
}

- (void)trySources:(NSArray<APISource *> *)sources
              index:(NSInteger)index
            keyword:(NSString *)keyword
              count:(NSInteger)count
         generation:(NSInteger)gen
       anySucceeded:(BOOL)anySucceeded
          lastError:(NSError *)lastError
         completion:(OnlineSearchCompletion)completion {
    if (gen != self.generation) {
        return; // 已被新一轮搜索取代
    }
    if (index >= (NSInteger)sources.count) {
        if (anySucceeded) {
            if (completion) {
                completion(@[], sources.lastObject, nil);
            }
        } else if (completion) {
            NSError *err = lastError ?: OnlineMakeError(@"网络源不可用，请检查设置或改用本地导入");
            completion(nil, nil, err);
        }
        return;
    }
    APISource *source = sources[(NSUInteger)index];
    id<OnlineSourceAdapter> adapter = [OnlineSearchService adapterForType:source.type];
    if (!adapter) {
        [self trySources:sources index:index + 1 keyword:keyword count:count generation:gen anySucceeded:anySucceeded lastError:lastError completion:completion];
        return;
    }
    NSURLSessionDataTask *task = [adapter searchKeyword:keyword page:1 count:count source:source completion:^(NSArray<OnlineSong *> *songs, NSError *error) {
        if (gen != self.generation) {
            return;
        }
        if (error || songs.count == 0) {
            // 当前源失败或无结果 → 尝试下一个源
            NSError *nextError = error ?: lastError;
            [self trySources:sources
                       index:index + 1
                     keyword:keyword
                       count:count
                  generation:gen
                anySucceeded:(anySucceeded || error == nil)
                   lastError:nextError
                  completion:completion];
        } else if (completion) {
            // 第一个成功的源返回结果
            completion(songs, source, nil);
        }
    }];
    if (gen == self.generation) {
        self.currentTask = task;
    }
}

@end
