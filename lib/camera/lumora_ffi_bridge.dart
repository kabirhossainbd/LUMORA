import 'dart:ffi' as ffi;
import 'dart:io';

typedef _IsReadyNative = ffi.Int32 Function();
typedef _IsReadyDart = int Function();

typedef _SetManualControlsNative = ffi.Void Function(
  ffi.Int32 iso,
  ffi.Int64 exposureNs,
  ffi.Float focusDiopters,
  ffi.Float wbKelvin,
  ffi.Int32 resetAll,
);
typedef _SetManualControlsDart = void Function(
  int iso,
  int exposureNs,
  double focusDiopters,
  double wbKelvin,
  int resetAll,
);

typedef _SetZoomNative = ffi.Void Function(ffi.Float zoom);
typedef _SetZoomDart = void Function(double zoom);

typedef _SetFocusPointNative = ffi.Void Function(ffi.Float x, ffi.Float y);
typedef _SetFocusPointDart = void Function(double x, double y);

/// Direct C-ABI FFI bridge to `liblumora_jni.so` on Android.
/// Bypasses MethodChannel serialization and platform-thread hops for
/// real-time 60/120fps Pro Wheel, Zoom, and Tap-to-Focus controls.
class LumoraFfiBridge {
  LumoraFfiBridge._() {
    if (!Platform.isAndroid) return;
    try {
      final lib = ffi.DynamicLibrary.open('liblumora_jni.so');
      _isReady = lib
          .lookup<ffi.NativeFunction<_IsReadyNative>>('lumora_ffi_is_ready')
          .asFunction<_IsReadyDart>();
      _setManualControls = lib
          .lookup<ffi.NativeFunction<_SetManualControlsNative>>(
            'lumora_ffi_set_manual_controls',
          )
          .asFunction<_SetManualControlsDart>();
      _setZoom = lib
          .lookup<ffi.NativeFunction<_SetZoomNative>>('lumora_ffi_set_zoom')
          .asFunction<_SetZoomDart>();
      _setFocusPoint = lib
          .lookup<ffi.NativeFunction<_SetFocusPointNative>>(
            'lumora_ffi_set_focus_point',
          )
          .asFunction<_SetFocusPointDart>();
      _loaded = true;
    } catch (_) {
      _loaded = false;
    }
  }

  static final LumoraFfiBridge instance = LumoraFfiBridge._();

  bool _loaded = false;
  late final _IsReadyDart _isReady;
  late final _SetManualControlsDart _setManualControls;
  late final _SetZoomDart _setZoom;
  late final _SetFocusPointDart _setFocusPoint;

  bool get isReady => _loaded && _isReady() == 1;

  void setManualControls({
    int? iso,
    int? exposureTimeNs,
    double? focusDistanceDiopters,
    double? wbKelvin,
    bool resetAll = false,
  }) {
    if (!isReady) return;
    _setManualControls(
      iso ?? -1,
      exposureTimeNs ?? -1,
      focusDistanceDiopters ?? -1.0,
      wbKelvin ?? -1.0,
      resetAll ? 1 : 0,
    );
  }

  void setZoom(double zoom) {
    if (!isReady) return;
    _setZoom(zoom);
  }

  void setFocusPoint(double x, double y) {
    if (!isReady) return;
    _setFocusPoint(x, y);
  }
}
