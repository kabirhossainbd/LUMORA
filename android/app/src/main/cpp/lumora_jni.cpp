#include <jni.h>
#include <cstdint>
#include <mutex>
#include <vector>

#include "lumora/color_science.h"
#include "lumora/lumora_c_api.h"

namespace {
JavaVM* g_vm = nullptr;
std::mutex g_engine_mutex;
jobject g_camera_engine = nullptr;
jmethodID g_set_manual_mid = nullptr;
jmethodID g_set_zoom_mid = nullptr;
jmethodID g_set_focus_mid = nullptr;

class ScopedJniEnv {
 public:
  ScopedJniEnv() = default;
  ~ScopedJniEnv() {
    if (attached_ && g_vm) {
      g_vm->DetachCurrentThread();
    }
  }
  JNIEnv* get() {
    if (!g_vm) return nullptr;
    JNIEnv* env = nullptr;
    const jint status = g_vm->GetEnv(reinterpret_cast<void**>(&env), JNI_VERSION_1_6);
    if (status == JNI_OK) return env;
    if (status == JNI_EDETACHED) {
      if (g_vm->AttachCurrentThread(&env, nullptr) == JNI_OK) {
        attached_ = true;
        return env;
      }
    }
    return nullptr;
  }

 private:
  bool attached_ = false;
};
}  // namespace

extern "C" {

JNIEXPORT jint JNICALL JNI_OnLoad(JavaVM* vm, void* /* reserved */) {
  g_vm = vm;
  return JNI_VERSION_1_6;
}

JNIEXPORT void JNICALL
Java_com_example_lumora_camera_LumoraNativeBridge_nativeRegisterEngine(
    JNIEnv* env, jobject /* thiz */, jobject engine) {
  std::lock_guard<std::mutex> lock(g_engine_mutex);
  if (g_camera_engine) {
    env->DeleteGlobalRef(g_camera_engine);
    g_camera_engine = nullptr;
  }
  g_set_manual_mid = nullptr;
  g_set_zoom_mid = nullptr;
  g_set_focus_mid = nullptr;
  if (!engine) return;

  g_camera_engine = env->NewGlobalRef(engine);
  jclass cls = env->GetObjectClass(engine);
  if (cls) {
    g_set_manual_mid = env->GetMethodID(cls, "setManualControlsFfi", "(IJFFZ)V");
    g_set_zoom_mid = env->GetMethodID(cls, "setZoomFfi", "(F)V");
    g_set_focus_mid = env->GetMethodID(cls, "setFocusPointFfi", "(FF)V");
    env->DeleteLocalRef(cls);
  }
}

JNIEXPORT void JNICALL
Java_com_example_lumora_camera_LumoraNativeBridge_nativeUnregisterEngine(
    JNIEnv* env, jobject /* thiz */) {
  std::lock_guard<std::mutex> lock(g_engine_mutex);
  if (g_camera_engine) {
    env->DeleteGlobalRef(g_camera_engine);
    g_camera_engine = nullptr;
  }
  g_set_manual_mid = nullptr;
  g_set_zoom_mid = nullptr;
  g_set_focus_mid = nullptr;
}

__attribute__((visibility("default"))) __attribute__((used))
int32_t lumora_ffi_is_ready() {
  std::lock_guard<std::mutex> lock(g_engine_mutex);
  return (g_vm != nullptr && g_camera_engine != nullptr &&
          g_set_manual_mid != nullptr && g_set_zoom_mid != nullptr &&
          g_set_focus_mid != nullptr)
             ? 1
             : 0;
}

__attribute__((visibility("default"))) __attribute__((used))
void lumora_ffi_set_manual_controls(
    int32_t iso, int64_t exposure_ns, float focus_diopters,
    float wb_kelvin, int32_t reset_all) {
  std::lock_guard<std::mutex> lock(g_engine_mutex);
  if (!g_camera_engine || !g_set_manual_mid) return;
  ScopedJniEnv jni;
  JNIEnv* env = jni.get();
  if (!env) return;
  env->CallVoidMethod(
      g_camera_engine,
      g_set_manual_mid,
      static_cast<jint>(iso),
      static_cast<jlong>(exposure_ns),
      static_cast<jfloat>(focus_diopters),
      static_cast<jfloat>(wb_kelvin),
      reset_all != 0 ? JNI_TRUE : JNI_FALSE);
  if (env->ExceptionCheck()) env->ExceptionClear();
}

__attribute__((visibility("default"))) __attribute__((used))
void lumora_ffi_set_zoom(float zoom) {
  std::lock_guard<std::mutex> lock(g_engine_mutex);
  if (!g_camera_engine || !g_set_zoom_mid) return;
  ScopedJniEnv jni;
  JNIEnv* env = jni.get();
  if (!env) return;
  env->CallVoidMethod(g_camera_engine, g_set_zoom_mid, static_cast<jfloat>(zoom));
  if (env->ExceptionCheck()) env->ExceptionClear();
}

__attribute__((visibility("default"))) __attribute__((used))
void lumora_ffi_set_focus_point(float x, float y) {
  std::lock_guard<std::mutex> lock(g_engine_mutex);
  if (!g_camera_engine || !g_set_focus_mid) return;
  ScopedJniEnv jni;
  JNIEnv* env = jni.get();
  if (!env) return;
  env->CallVoidMethod(
      g_camera_engine, g_set_focus_mid, static_cast<jfloat>(x), static_cast<jfloat>(y));
  if (env->ExceptionCheck()) env->ExceptionClear();
}

JNIEXPORT jstring JNICALL
Java_com_example_lumora_camera_LumoraNativeBridge_nativeEngineVersion(
    JNIEnv* env, jobject /* thiz */) {
  return env->NewStringUTF(lumora_engine_version());
}

JNIEXPORT jfloatArray JNICALL
Java_com_example_lumora_camera_LumoraNativeBridge_nativeParseCubeLutRgba(
    JNIEnv* env, jobject /* thiz */, jstring cube_text) {
  if (!cube_text) return nullptr;
  const char* utf = env->GetStringUTFChars(cube_text, nullptr);
  if (!utf) return nullptr;

  int lut_size = 0;
  float* rgba_data = nullptr;
  const int ok = lumora_parse_cube_lut_rgba(utf, &lut_size, &rgba_data);
  env->ReleaseStringUTFChars(cube_text, utf);

  if (!ok || !rgba_data || lut_size < 2) {
    lumora_free_lut_buffer(rgba_data);
    return nullptr;
  }

  const jsize total_floats =
      1 + static_cast<jsize>(lut_size) * lut_size * lut_size * 4;
  std::vector<jfloat> packed(static_cast<size_t>(total_floats));
  packed[0] = static_cast<jfloat>(lut_size);
  for (jsize i = 1; i < total_floats; ++i) {
    packed[static_cast<size_t>(i)] = rgba_data[i - 1];
  }
  lumora_free_lut_buffer(rgba_data);

  jfloatArray result = env->NewFloatArray(total_floats);
  if (result) {
    env->SetFloatArrayRegion(result, 0, total_floats, packed.data());
  }
  return result;
}

JNIEXPORT jboolean JNICALL
Java_com_example_lumora_camera_LumoraNativeBridge_nativeProcessRgba8(
    JNIEnv* env, jobject /* thiz */, jbyteArray src_rgba, jbyteArray dst_rgba,
    jint width, jint height, jfloatArray params_arr, jstring cube_text) {
  if (!src_rgba || !dst_rgba || !params_arr) return JNI_FALSE;
  if (env->GetArrayLength(params_arr) < 10) return JNI_FALSE;

  jfloat p[10];
  env->GetFloatArrayRegion(params_arr, 0, 10, p);
  LumoraProcessParamsC c_params{
      p[0], p[1], p[2], p[3], p[4],
      p[5], p[6], p[7], p[8], p[9],
  };

  jbyte* src_ptr = env->GetByteArrayElements(src_rgba, nullptr);
  jbyte* dst_ptr = env->GetByteArrayElements(dst_rgba, nullptr);
  const char* cube_utf = cube_text ? env->GetStringUTFChars(cube_text, nullptr) : nullptr;

  const int ok = lumora_process_rgba8(
      reinterpret_cast<const uint8_t*>(src_ptr),
      reinterpret_cast<uint8_t*>(dst_ptr),
      width, height, &c_params, cube_utf);

  if (cube_utf) env->ReleaseStringUTFChars(cube_text, cube_utf);
  env->ReleaseByteArrayElements(src_rgba, src_ptr, JNI_ABORT);
  env->ReleaseByteArrayElements(dst_rgba, dst_ptr, 0);
  return ok == 1 ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT jfloatArray JNICALL
Java_com_example_lumora_camera_LumoraNativeBridge_nativeComputeWbGains(
    JNIEnv* env, jobject /* thiz */, jfloat kelvin, jfloat tint) {
  const lumora::RgbColor gains = lumora::ComputeWhiteBalanceGains(kelvin, tint);
  jfloat out[3] = {gains.r, gains.g, gains.b};
  jfloatArray result = env->NewFloatArray(3);
  if (result) {
    env->SetFloatArrayRegion(result, 0, 3, out);
  }
  return result;
}

JNIEXPORT jfloatArray JNICALL
Java_com_example_lumora_camera_LumoraNativeBridge_nativeComputeLumaHistogram(
    JNIEnv* env, jobject /* thiz */, jbyteArray rgba, jint width, jint height,
    jint num_bins) {
  if (!rgba || num_bins <= 0) return nullptr;
  jbyte* ptr = env->GetByteArrayElements(rgba, nullptr);
  std::vector<float> bins(static_cast<size_t>(num_bins), 0.0f);
  const int ok = lumora_compute_luma_histogram_rgba8(
      reinterpret_cast<const uint8_t*>(ptr), width, height, num_bins,
      bins.data());
  env->ReleaseByteArrayElements(rgba, ptr, JNI_ABORT);
  if (ok != 1) return nullptr;

  jfloatArray result = env->NewFloatArray(num_bins);
  if (result) {
    env->SetFloatArrayRegion(result, 0, num_bins, bins.data());
  }
  return result;
}

JNIEXPORT jboolean JNICALL
Java_com_example_lumora_camera_LumoraNativeBridge_nativeFuseBurstRgba8(
    JNIEnv* env, jobject /* thiz */, jobjectArray frames_arr,
    jbyteArray dst_rgba, jint width, jint height, jboolean hdr_mode) {
  if (!frames_arr || !dst_rgba) return JNI_FALSE;
  const jsize count = env->GetArrayLength(frames_arr);
  if (count <= 0) return JNI_FALSE;

  std::vector<jbyteArray> j_arrays(static_cast<size_t>(count));
  std::vector<jbyte*> j_ptrs(static_cast<size_t>(count));
  std::vector<const uint8_t*> c_ptrs(static_cast<size_t>(count));

  for (jsize i = 0; i < count; ++i) {
    jbyteArray arr =
        static_cast<jbyteArray>(env->GetObjectArrayElement(frames_arr, i));
    if (!arr) return JNI_FALSE;
    j_arrays[i] = arr;
    j_ptrs[i] = env->GetByteArrayElements(arr, nullptr);
    c_ptrs[i] = reinterpret_cast<const uint8_t*>(j_ptrs[i]);
  }

  jbyte* dst_ptr = env->GetByteArrayElements(dst_rgba, nullptr);
  const int ok = lumora_fuse_burst_rgba8(
      c_ptrs.data(), static_cast<int>(count),
      reinterpret_cast<uint8_t*>(dst_ptr), width, height,
      hdr_mode == JNI_TRUE ? 1 : 0);

  env->ReleaseByteArrayElements(dst_rgba, dst_ptr, 0);
  for (jsize i = 0; i < count; ++i) {
    env->ReleaseByteArrayElements(j_arrays[i], j_ptrs[i], JNI_ABORT);
    env->DeleteLocalRef(j_arrays[i]);
  }
  return ok == 1 ? JNI_TRUE : JNI_FALSE;
}

}  // extern "C"
