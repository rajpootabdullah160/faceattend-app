#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// One ONNX Runtime model whose input is called `image` and whose outputs are 32-bit floats.
@interface FaceRuntime : NSObject
- (nullable instancetype)initWithPath:(NSString *)path
                            optimised:(BOOL)optimised
                              threads:(int)threads
                                error:(NSError **)error;
/// `images` holds bytes shaped N, height, width, 3.
- (nullable NSDictionary<NSString *, NSData *> *)run:(NSData *)images
                                               shape:(NSArray<NSNumber *> *)shape
                                               error:(NSError **)error;
- (instancetype)init NS_UNAVAILABLE;
@end

NS_ASSUME_NONNULL_END
