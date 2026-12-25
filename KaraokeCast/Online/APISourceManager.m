//
//  APISourceManager.m
//  KaraokeCast
//

#import "APISourceManager.h"

NSString * const APISourceManagerDidChangeNotification = @"APISourceManagerDidChangeNotification";
static NSString * const kSourcesKey = @"ktv.api.sources";

@interface APISourceManager ()
@property (nonatomic, strong) NSMutableArray<APISource *> *items;
@end

@implementation APISourceManager

+ (instancetype)sharedManager {
    static APISourceManager *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[APISourceManager alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        [self load];
    }
    return self;
}

- (void)load {
    NSString *json = [[NSUserDefaults standardUserDefaults] stringForKey:kSourcesKey];
    NSMutableArray *list = nil;
    if (json.length > 0) {
        NSData *data = [json dataUsingEncoding:NSUTF8StringEncoding];
        id object = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        if ([object isKindOfClass:[NSArray class]]) {
            list = [NSMutableArray array];
            for (NSDictionary *dict in object) {
                if ([dict isKindOfClass:[NSDictionary class]]) {
                    [list addObject:[APISource sourceWithDictionary:dict]];
                }
            }
        }
    }
    if (!list) {
        list = [[APISource defaultSources] mutableCopy];
        self.items = list;
        [self persist];
    } else {
        self.items = list;
    }
}

- (void)persist {
    NSMutableArray *array = [NSMutableArray array];
    for (APISource *source in self.items) {
        [array addObject:[source dictionaryRepresentation]];
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:array options:0 error:nil];
    NSString *json = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
    [[NSUserDefaults standardUserDefaults] setObject:json ?: @"[]" forKey:kSourcesKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:APISourceManagerDidChangeNotification object:nil];
    });
}

- (NSArray<APISource *> *)sources {
    @synchronized (self) {
        NSMutableArray *copies = [NSMutableArray array];
        for (APISource *source in self.items) {
            [copies addObject:[source copy]];
        }
        return copies;
    }
}

- (NSArray<APISource *> *)enabledSourcesForVideo:(BOOL)video {
    @synchronized (self) {
        NSMutableArray *result = [NSMutableArray array];
        for (APISource *source in self.items) {
            if (!source.enabled) {
                continue;
            }
            BOOL isVideoSource = [APISource isVideoType:source.type];
            if (isVideoSource == video) {
                [result addObject:[source copy]];
            }
        }
        return result;
    }
}

- (APISource *)sourceWithId:(NSString *)sourceId {
    if (sourceId.length == 0) {
        return nil;
    }
    @synchronized (self) {
        for (APISource *source in self.items) {
            if ([source.sourceId isEqualToString:sourceId]) {
                return [source copy];
            }
        }
    }
    return nil;
}

- (void)saveSources:(NSArray<APISource *> *)sources {
    @synchronized (self) {
        self.items = [sources mutableCopy];
        [self persist];
    }
}

- (void)addSource:(APISource *)source {
    if (!source) {
        return;
    }
    @synchronized (self) {
        [self.items addObject:source];
        [self persist];
    }
}

- (void)removeSourceAtIndex:(NSInteger)index {
    @synchronized (self) {
        if (index >= 0 && index < (NSInteger)self.items.count) {
            [self.items removeObjectAtIndex:(NSUInteger)index];
            [self persist];
        }
    }
}

- (void)moveSourceFromIndex:(NSInteger)from toIndex:(NSInteger)to {
    @synchronized (self) {
        NSInteger count = (NSInteger)self.items.count;
        if (from < 0 || from >= count || to < 0 || to >= count || from == to) {
            return;
        }
        APISource *item = self.items[(NSUInteger)from];
        [self.items removeObjectAtIndex:(NSUInteger)from];
        [self.items insertObject:item atIndex:(NSUInteger)to];
        [self persist];
    }
}

- (void)resetToDefaults {
    @synchronized (self) {
        self.items = [[APISource defaultSources] mutableCopy];
        [self persist];
    }
}

@end
