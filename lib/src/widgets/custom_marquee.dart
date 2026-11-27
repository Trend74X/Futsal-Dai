import 'package:flutter/material.dart';

class MarqueeText extends StatefulWidget {
  final String text;
  final TextStyle? style;
  final double velocity; // Pixels per second
  final double gap; // Space between repeated texts

  const MarqueeText({
    super.key,
    required this.text,
    this.style,
    this.velocity = 40.0,
    this.gap = 60.0,
  });

  @override
  State<MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<MarqueeText>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  double _scrollDistance = 0.0;
  double _textWidth = 0.0;
  bool _isAnimating = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this);
  }

  @override
  void didUpdateWidget(covariant MarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text ||
        oldWidget.style != widget.style ||
        oldWidget.velocity != widget.velocity ||
        oldWidget.gap != widget.gap) {
      _controller.stop();
      _isAnimating = false;
      _textWidth = 0.0;
    }
  }

  double _measureTextWidth(BuildContext context) {
    final textPainter = TextPainter(
      text: TextSpan(
        text: widget.text,
        style: widget.style ?? DefaultTextStyle.of(context).style,
      ),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();

    return textPainter.width;
  }

  void _ensureAnimation(double containerWidth) {
    if (_textWidth == 0.0) {
      _textWidth = _measureTextWidth(context);
    }

    final shouldScroll = _textWidth > containerWidth - 16.0;

    if (shouldScroll && !_isAnimating) {
      _scrollDistance = _textWidth + widget.gap;
      final durationMs = ((_scrollDistance / widget.velocity) * 1000).toInt();

      _controller.duration = Duration(milliseconds: durationMs);
      _isAnimating = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _isAnimating) {
          _controller.repeat();
        }
      });
    } else if (!shouldScroll && _isAnimating) {
      _controller.stop();
      _isAnimating = false;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _ensureAnimation(constraints.maxWidth);

        final textWidget = Text(
          widget.text,
          style: widget.style,
          maxLines: 1,
          softWrap: false,
        );

        if (!_isAnimating) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8.0),
            child: textWidget,
          );
        }

        return ClipRect(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              return Transform.translate(
                offset: Offset(-_controller.value * _scrollDistance, 0),
                child: child,
              );
            },
            child: OverflowBox(
              maxWidth: double.infinity,
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  textWidget,
                  SizedBox(width: widget.gap),
                  textWidget,
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}