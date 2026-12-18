import 'package:flutter/material.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';

/// patched slider.dart with RtL support
class _SliderDefaultsM3 extends SliderThemeData {
  _SliderDefaultsM3(this.context)
      : super(trackHeight: 4.0);

  final BuildContext context;
  late final ColorScheme _colors = Theme.of(context).colorScheme;

  @override
  Color? get activeTrackColor => _colors.primary;

  @override
  Color? get inactiveTrackColor => _colors.surfaceContainerHighest;

  @override
  Color? get secondaryActiveTrackColor => _colors.primary.toOpacity(0.54);

  @override
  Color? get disabledActiveTrackColor => _colors.onSurface.toOpacity(0.38);

  @override
  Color? get disabledInactiveTrackColor => _colors.onSurface.toOpacity(0.12);

  @override
  Color? get disabledSecondaryActiveTrackColor => _colors.onSurface.toOpacity(0.12);

  @override
  Color? get activeTickMarkColor => _colors.onPrimary.toOpacity(0.38);

  @override
  Color? get inactiveTickMarkColor => _colors.onSurfaceVariant.toOpacity(0.38);

  @override
  Color? get disabledActiveTickMarkColor => _colors.onSurface.toOpacity(0.38);

  @override
  Color? get disabledInactiveTickMarkColor => _colors.onSurface.toOpacity(0.38);

  @override
  Color? get thumbColor => _colors.primary;

  @override
  Color? get disabledThumbColor => Color.alphaBlend(_colors.onSurface.toOpacity(0.38), _colors.surface);

  @override
  Color? get overlayColor => WidgetStateColor.resolveWith((Set<WidgetState> states) {
    if (states.contains(WidgetState.dragged)) {
      return _colors.primary.toOpacity(0.1);
    }
    if (states.contains(WidgetState.hovered)) {
      return _colors.primary.toOpacity(0.08);
    }
    if (states.contains(WidgetState.focused)) {
      return _colors.primary.toOpacity(0.1);
    }

    return Colors.transparent;
  });

  @override
  TextStyle? get valueIndicatorTextStyle => Theme.of(context).textTheme.labelMedium!.copyWith(
    color: _colors.onPrimary,
  );

  @override
  SliderComponentShape? get valueIndicatorShape => const DropSliderValueIndicatorShape();
}

class CustomSlider extends StatefulWidget {
  const CustomSlider({required this.min, required this.max, required this.value, required this.divisions, required this.onChanged, required this.focusNode, this.reversed = false, super.key});

  final double min;

  final double max;

  final double value;

  final int? divisions;

  final void Function(double)? onChanged;

  final FocusNode? focusNode;

  final bool reversed;

  @override
  State<CustomSlider> createState() => _CustomSliderState();
}

class _CustomSliderState extends State<CustomSlider> {
  late double value;

  @override
  void initState() {
    super.initState();
    value = widget.value;
  }

  @override
  void didUpdateWidget(CustomSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value) {
      setState(() {
        value = widget.value;
      });
    }
  }

  double _valueFromDx(double dx, double width) {
    final divs = widget.divisions;
    if (divs == null || divs <= 0) {
      return (dx / width) * (widget.max - widget.min) + widget.min;
    }
    final gap = width / divs;
    final gapValue = (widget.max - widget.min) / divs;
    return (dx / gap).round() * gapValue + widget.min;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final theme = _SliderDefaultsM3(context);
    final divs = widget.divisions;
    final enabled = widget.max - widget.min > 0 && widget.onChanged != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
      child: enabled ? LayoutBuilder(
        builder: (context, constraints) => MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTapDown: (details){
              var dx = details.localPosition.dx;
              if(widget.reversed){
                dx = constraints.maxWidth - dx;
              }
              widget.onChanged?.call(_valueFromDx(dx, constraints.maxWidth));
            },
            onVerticalDragUpdate: (details){
              var dx = details.localPosition.dx;
              if(dx > constraints.maxWidth || dx < 0)  return;
              if(widget.reversed){
                dx = constraints.maxWidth - dx;
              }
              widget.onChanged?.call(_valueFromDx(dx, constraints.maxWidth));
            },
            child: SizedBox(
              height: 24,
              child: Center(
                child: SizedBox(
                  height: 24,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: Center(
                          child: Container(
                            width: double.infinity,
                            height: 4,
                            decoration: BoxDecoration(
                                color: theme.inactiveTrackColor,
                                borderRadius: const BorderRadius.all(Radius.circular(AppRadius.track))
                            ),
                          ),
                        ),
                      ),
                      if(divs != null && divs > 0 && constraints.maxWidth / divs > 10)
                        Positioned.fill(
                          child: Row(
                            children: (){
                              var res = <Widget>[];
                              for(int i = 0; i<divs-1; i++){
                                res.add(const Spacer());
                                res.add(Container(
                                  width: 4,
                                  height: 4,
                                  decoration: BoxDecoration(
                                    color: colorScheme.surface.withRed(10),
                                    shape: BoxShape.circle,
                                  ),
                                ));
                              }
                              res.add(const Spacer());
                              return res;
                            }.call(),
                          ),
                        ),
                        Positioned(
                          top: 0,
                          bottom: 0,
                          left: widget.reversed ? null : 0,
                          right: widget.reversed ? 0 : null,
                          child: Center(
                            child: Container(
                              width: constraints.maxWidth * ((value - widget.min) / (widget.max - widget.min)),
                              height: 4,
                              decoration: BoxDecoration(
                                  color: theme.activeTrackColor,
                                  borderRadius: const BorderRadius.all(Radius.circular(AppRadius.track))
                              ),
                            ),
                          )
                        ),
                      Positioned(
                        top: 0,
                        bottom: 0,
                        left: widget.reversed ? null : constraints.maxWidth * ((value - widget.min) / (widget.max - widget.min))-7,
                        right: !widget.reversed ? null : constraints.maxWidth * ((value - widget.min) / (widget.max - widget.min))-7,
                        child: Center(
                          child: Container(
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              color: theme.activeTrackColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                      )
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ) : null,
    );
  }
}