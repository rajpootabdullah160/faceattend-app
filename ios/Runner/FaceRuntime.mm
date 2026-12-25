#import "FaceRuntime.h"

#include <memory>
#include <stdexcept>
#include <string>
#include <vector>

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdocumentation"
#pragma clang diagnostic ignored "-Wquoted-include-in-framework-header"
#import <onnxruntime/onnxruntime_cxx_api.h>
#pragma clang diagnostic pop

static void fail(NSError **error, const char *reason) {
  if (error == nil) return;
  NSString *text = [NSString stringWithUTF8String:reason] ?: @"";
  *error = [NSError errorWithDomain:@"FaceRuntime" code:1 userInfo:@{NSLocalizedDescriptionKey : text}];
}

static Ort::Env &environment() {
  static Ort::Env env(ORT_LOGGING_LEVEL_WARNING, "FaceAttend");
  return env;
}

@implementation FaceRuntime {
  std::unique_ptr<Ort::Session> _session;
  std::vector<std::string> _outputs;
}

- (nullable instancetype)initWithPath:(NSString *)path
                            optimised:(BOOL)optimised
                              threads:(int)threads
                                error:(NSError **)error {
  self = [super init];
  if (self == nil) return nil;
  try {
    Ort::SessionOptions options;
    if (optimised) {
      options.AddConfigEntry("session.intra_op.allow_spinning", "0");
      options.AppendExecutionProvider("XNNPACK", {{"intra_op_num_threads", std::to_string(threads)}});
      options.SetIntraOpNumThreads(1);
    } else {
      options.SetIntraOpNumThreads(threads);
    }
    _session = std::make_unique<Ort::Session>(environment(), path.fileSystemRepresentation, options);
    Ort::AllocatorWithDefaultOptions allocator;
    for (size_t i = 0; i < _session->GetOutputCount(); i++) {
      _outputs.emplace_back(_session->GetOutputNameAllocated(i, allocator).get());
    }
    return self;
  } catch (const std::exception &problem) {
    fail(error, problem.what());
    return nil;
  }
}

- (nullable NSDictionary<NSString *, NSData *> *)run:(NSData *)images
                                               shape:(NSArray<NSNumber *> *)shape
                                               error:(NSError **)error {
  try {
    std::vector<int64_t> sizes;
    for (NSNumber *size in shape) sizes.push_back(size.longLongValue);
    std::vector<const char *> names;
    for (const auto &name : _outputs) names.push_back(name.c_str());
    // The runtime only reads its inputs. A length that does not fit the shape is refused here.
    auto memory = Ort::MemoryInfo::CreateCpu(OrtArenaAllocator, OrtMemTypeDefault);
    auto input = Ort::Value::CreateTensor<uint8_t>(
        memory, const_cast<uint8_t *>(static_cast<const uint8_t *>(images.bytes)), images.length, sizes.data(),
        sizes.size());
    const char *inputName = "image";
    auto values = _session->Run(Ort::RunOptions{nullptr}, &inputName, &input, 1, names.data(), names.size());
    NSMutableDictionary<NSString *, NSData *> *reply = [NSMutableDictionary dictionary];
    for (size_t i = 0; i < values.size(); i++) {
      auto info = values[i].GetTensorTypeAndShapeInfo();
      if (info.GetElementType() != ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT) throw std::runtime_error("Unexpected output.");
      reply[@(names[i])] = [NSData dataWithBytes:values[i].GetTensorData<float>()
                                          length:info.GetElementCount() * sizeof(float)];
    }
    return reply;
  } catch (const std::exception &problem) {
    fail(error, problem.what());
    return nil;
  }
}

@end
