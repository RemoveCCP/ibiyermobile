import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../theme/theme.dart';

/// The Ibiyer Harness / Rongsunai R mark, from `assets/brand/ibiyer-logo.png`.
///
/// [tile] uses the pale rounded tile from `ibiyer-harness-icon.png` (splash,
/// about, QR sharing); otherwise the transparent R logo is drawn. [color]
/// tints the logo to a single quiet colour for footer accents.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 28, this.color, this.tile = false});

  final double size;
  final Color? color;
  final bool tile;

  static const aspect = 1.0;
  static const visualCentre = Offset(0.5, 0.5);

  static Offset opticalShift(double size) => Offset.zero;

  @override
  Widget build(BuildContext context) {
    Widget image = Image.asset(
      tile ? 'assets/brand/ibiyer-harness-icon.png' : 'assets/brand/ibiyer-logo.png',
      width: size * aspect,
      height: size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
    );
    if (color case final color? when !tile) {
      image = ColorFiltered(colorFilter: ColorFilter.mode(color, BlendMode.srcIn), child: image);
    }
    return Semantics(label: 'Ibiyer办公', image: true, child: image);
  }
}

/// The R mark and a wordmark on one line. Sizing follows the original lockup
/// contract so existing drawer/footer layouts keep their geometry.
class BrandLockup extends StatelessWidget {
  const BrandLockup({
    super.key,
    this.height = 20,
    this.fontSize,
    this.label = 'Ibiyer办公',
    this.color,
    this.glyphColor,
    this.word,
  });

  final double height;
  final double? fontSize;
  final String label;
  final Color? color;
  final Color? glyphColor;
  final Widget? word;

  static const glyphScale = 1.25;
  static const gapScale = 0.36;
  static const xHeight = 0.528;
  static const capHeight = 0.711;

  static double centreRise(String label, double size) =>
      (label.contains(RegExp('[a-z]')) ? xHeight : capHeight) * size / 2;

  static double wordInset(double size) => size * glyphScale * BrandMark.aspect + size * gapScale;

  double get _size => fontSize ?? height * 0.95;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final drawn = MediaQuery.textScalerOf(context).scale(_size);
    final glyph = drawn * glyphScale;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        _GlyphBaseline(
          baseline: glyph * BrandMark.visualCentre.dy + centreRise(label, drawn),
          child: BrandMark(size: glyph, color: glyphColor),
        ),
        SizedBox(width: drawn * gapScale),
        word ??
            Text(
              label,
              style: AppType.wordmark(size: _size, color: color ?? scheme.onSurface),
            ),
      ],
    );
  }
}

class _GlyphBaseline extends SingleChildRenderObjectWidget {
  const _GlyphBaseline({required this.baseline, required super.child});

  final double baseline;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderGlyphBaseline(baseline);

  @override
  void updateRenderObject(BuildContext context, _RenderGlyphBaseline renderObject) {
    renderObject.baseline = baseline;
  }
}

class _RenderGlyphBaseline extends RenderProxyBox {
  _RenderGlyphBaseline(this._baseline);

  double _baseline;

  set baseline(double value) {
    if (value == _baseline) return;
    _baseline = value;
    markNeedsLayout();
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) => _baseline;

  @override
  double? computeDryBaseline(BoxConstraints constraints, TextBaseline baseline) => _baseline;
}
