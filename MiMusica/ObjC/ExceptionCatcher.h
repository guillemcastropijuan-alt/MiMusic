#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Captura los errores "duros" de Objective-C (NSException) que Swift no puede capturar
/// y que si no cerrarían la app (por ejemplo, un archivo de audio que el sistema no acepta).
@interface ExceptionCatcher : NSObject
+ (BOOL)catchException:(void (NS_NOESCAPE ^)(void))tryBlock error:(NSError * _Nullable * _Nullable)error;
@end

NS_ASSUME_NONNULL_END
