//
//  CrashLogger.h
//  KaraokeCast
//
//  轻量崩溃诊断：把未捕获异常 / 信号崩溃的调用栈写到 Documents/crash_log.txt，
//  并把关键步骤写入 Documents/last_steps.txt（可通过爱思助手文件管理读取）。
//

#import <Foundation/Foundation.h>

@interface CrashLogger : NSObject

+ (void)install;
+ (void)logStep:(NSString *)step;

@end
