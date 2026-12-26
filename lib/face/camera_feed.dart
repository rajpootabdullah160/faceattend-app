import 'dart:math';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'frame.dart';

/// The live camera. Frames stay in memory and only the newest one is kept.
abstract class CameraFeed {
  bool get active;
  bool get front;

  /// Upright picture size, zero until the first frame arrives.
  int get width;
  int get height;
  Widget preview();

  /// With [cropped], wide sensors give a 4:3 picture. [sharp] asks for Full HD, for faces further away.
  Future<void> open({required bool front, bool cropped = false, bool sharp = false});
  Future<void> close();

  /// The newest picture, scaled. Null while there is none.
  Frame? grab(int width, int height);
}

class PluginCamera implements CameraFeed {
  CameraController? _camera;
  CameraImage? _latest;
  bool _cropped = false;
  int _serial = 0;

  @override
  bool front = true;

  @override
  bool get active => _camera != null && !_camera!.value.hasError;

  /// iOS delivers upright pictures in BGRA, with the front camera already mirrored.
  static bool get _apple => defaultTargetPlatform == TargetPlatform.iOS;

  /// Clockwise quarter turns that bring a sensor picture upright.
  int get _turns {
    if (_apple) return 0;
    const degrees = {
      DeviceOrientation.portraitUp: 0,
      DeviceOrientation.landscapeLeft: 90,
      DeviceOrientation.portraitDown: 180,
      DeviceOrientation.landscapeRight: 270,
    };
    final sensor = _camera!.description.sensorOrientation, held = degrees[_camera!.value.deviceOrientation]!;
    return ((front ? sensor + held : sensor - held + 360) % 360) ~/ 90;
  }

  (int, int) get _whole {
    final image = _latest;
    if (image == null || _camera == null) return (0, 0);
    return _turns.isOdd ? (image.height, image.width) : (image.width, image.height);
  }

  (int, int) get _size {
    final (w, h) = _whole;
    if (!_cropped || w == 0) return (w, h);
    return w > h ? (min(w, h * 4 ~/ 3), h) : (w, min(h, w * 4 ~/ 3));
  }

  @override
  int get width => _size.$1;
  @override
  int get height => _size.$2;

  @override
  Widget preview() {
    final camera = _camera;
    final (w, h) = _whole;
    if (camera == null || !camera.value.isInitialized || w == 0) return const SizedBox();
    return ClipRect(
      child: SizedBox(
        width: width.toDouble(),
        height: height.toDouble(),
        child: OverflowBox(
          maxWidth: w.toDouble(),
          maxHeight: h.toDouble(),
          child: SizedBox(width: w.toDouble(), height: h.toDouble(), child: CameraPreview(camera)),
        ),
      ),
    );
  }

  @override
  Future<void> open({required bool front, bool cropped = false, bool sharp = false}) async {
    await close();
    final serial = ++_serial;
    final cameras = await availableCameras();
    if (cameras.isEmpty) throw CameraException('NoCamera', 'No camera');
    final wanted = front ? CameraLensDirection.front : CameraLensDirection.back;
    final chosen = cameras.firstWhere((c) => c.lensDirection == wanted, orElse: () => cameras.first);
    final camera = CameraController(chosen, sharp ? ResolutionPreset.veryHigh : ResolutionPreset.high,
        enableAudio: false, imageFormatGroup: _apple ? ImageFormatGroup.bgra8888 : ImageFormatGroup.yuv420);
    try {
      await camera.initialize();
      if (serial != _serial) throw CameraException('Closed', 'Closed');
      this.front = chosen.lensDirection == CameraLensDirection.front;
      _cropped = cropped;
      _camera = camera;
      await camera.startImageStream((image) {
        if (serial == _serial) _latest = image;
      });
      for (var i = 0; i < 200 && serial == _serial && _latest == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      if (serial == _serial && _latest == null) throw CameraException('NoFrames', 'No frames');
    } catch (_) {
      if (identical(_camera, camera)) _camera = null;
      await camera.dispose();
      rethrow;
    }
  }

  @override
  Future<void> close() async {
    _serial++;
    final camera = _camera;
    _camera = null;
    _latest = null;
    await camera?.dispose();
  }

  @override
  Frame? grab(int width, int height) {
    final image = _latest;
    if (image == null || _camera == null || image.planes.length < (_apple ? 1 : 3)) return null;
    final (uw, uh) = _whole;
    final (cw, ch) = _size;
    if (_apple) {
      return bgraFrame(image.planes[0].bytes, image.width, image.height, image.planes[0].bytesPerRow,
          mirrored: front, left: (uw - cw) / 2, top: (uh - ch) / 2, //
          cropWidth: cw, cropHeight: ch, width: width, height: height);
    }
    return uprightFrame(
      YuvPicture(image.width, image.height, [for (final p in image.planes) p.bytes],
          [for (final p in image.planes) p.bytesPerRow], [for (final p in image.planes) p.bytesPerPixel ?? 1]),
      turns: _turns,
      left: (uw - cw) / 2,
      top: (uh - ch) / 2,
      cropWidth: cw,
      cropHeight: ch,
      width: width,
      height: height,
    );
  }
}

/// Crops and scales an upright BGRA picture to RGB, undoing the mirror of a front camera so that
/// faces match those enrolled on other phones.
Frame bgraFrame(Uint8List pixels, int sw, int sh, int row, {required bool mirrored, required double left, //
    required double top, required int cropWidth, required int cropHeight, required int width, required int height}) {
  final frame = Frame(width, height), out = frame.pixels;
  final sx = cropWidth / width, sy = cropHeight / height, maxX = (sw - 1) * 256, maxY = (sh - 1) * 256;
  var o = 0;
  for (var y = 0; y < height; y++) {
    final iy = ((top + (y + .5) * sy - .5) * 256).toInt().clamp(0, maxY), y0 = iy >> 8, fy = iy & 255;
    final a = y0 * row, b = y0 + 1 < sh ? a + row : a;
    for (var x = 0; x < width; x++) {
      final u = left + (x + .5) * sx;
      final ix = (((mirrored ? sw - u : u) - .5) * 256).toInt().clamp(0, maxX), x0 = ix >> 8, fx = ix & 255;
      final l = x0 * 4, r = x0 + 1 < sw ? l + 4 : l;
      for (var c = 2; c >= 0; c--) {
        out[o++] = ((pixels[a + l + c] * (256 - fx) + pixels[a + r + c] * fx) * (256 - fy) +
                (pixels[b + l + c] * (256 - fx) + pixels[b + r + c] * fx) * fy + 32768) >>
            16;
      }
    }
  }
  return frame;
}

class YuvPicture {
  YuvPicture(this.width, this.height, this.planes, this.rows, this.steps);
  final int width, height;
  final List<Uint8List> planes;
  final List<int> rows, steps;
}

/// Turns, crops, scales and converts a camera picture to RGB in one pass.
Frame uprightFrame(YuvPicture p, {required int turns, required double left, required double top, //
    required int cropWidth, required int cropHeight, required int width, required int height}) {
  final frame = Frame(width, height), out = frame.pixels;
  final luma = p.planes[0], cb = p.planes[1], cr = p.planes[2];
  final yRow = p.rows[0], yStep = p.steps[0], cRow = p.rows[1], cStep = p.steps[1], dRow = p.rows[2], dStep = p.steps[2];
  final sw = p.width, sh = p.height, maxX = (sw - 1) * 256, maxY = (sh - 1) * 256;
  final sx = cropWidth / width, sy = cropHeight / height;
  var o = 0;
  for (var y = 0; y < height; y++) {
    final v = top + (y + .5) * sy;
    for (var x = 0; x < width; x++) {
      final u = left + (x + .5) * sx;
      final double px, py;
      switch (turns) {
        case 1:
          px = v;
          py = sh - u;
        case 2:
          px = sw - u;
          py = sh - v;
        case 3:
          px = sw - v;
          py = u;
        default:
          px = u;
          py = v;
      }
      var ix = ((px - .5) * 256).toInt(), iy = ((py - .5) * 256).toInt();
      if (ix < 0) ix = 0;
      if (iy < 0) iy = 0;
      if (ix > maxX) ix = maxX;
      if (iy > maxY) iy = maxY;
      final x0 = ix >> 8, y0 = iy >> 8, fx = ix & 255, fy = iy & 255;
      final right = x0 + 1 < sw ? yStep : 0, a = y0 * yRow + x0 * yStep, b = y0 + 1 < sh ? a + yRow : a;
      final l = ((luma[a] * (256 - fx) + luma[a + right] * fx) * (256 - fy) +
              (luma[b] * (256 - fx) + luma[b + right] * fx) * fy) >>
          6; // luma × 1024
      final cx = x0 >> 1, cy = y0 >> 1;
      final d = cb[cy * cRow + cx * cStep] - 128, e = cr[cy * dRow + cx * dStep] - 128;
      final r = (l + 1436 * e + 512) >> 10, g = (l - 352 * d - 731 * e + 512) >> 10, bl = (l + 1815 * d + 512) >> 10;
      out[o++] = r < 0 ? 0 : r > 255 ? 255 : r;
      out[o++] = g < 0 ? 0 : g > 255 ? 255 : g;
      out[o++] = bl < 0 ? 0 : bl > 255 ? 255 : bl;
    }
  }
  return frame;
}
