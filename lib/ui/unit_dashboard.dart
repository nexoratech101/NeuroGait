import 'dart:math';

import 'package:flutter/material.dart';

/// Main screen layout: actions on top, every connected unit's plot in the
/// middle, and the unit cards in a row along the bottom.
class UnitDashboard extends StatelessWidget {
  static const double _minPlotHeight = 110;
  static const int _cardsPerRow = 3;

  /// Below this height (phone sideways, split screen) the fixed parts do not
  /// fit, so the whole screen scrolls instead.
  static const double _scrollBelow = 480;
  static const double _scrollingPlotHeight = 140;

  final Widget toolbar;
  final Widget? alerts;
  final List<Widget> plots;
  final List<Widget> cards;

  const UnitDashboard({
    super.key,
    required this.toolbar,
    required this.plots,
    required this.cards,
    this.alerts,
  });

  @override
  Widget build(BuildContext context) {
    // SafeArea keeps the cards clear of the phone's navigation bar.
    return SafeArea(
      top: false,
      child: LayoutBuilder(
        builder: (context, box) {
          final scrolls = box.maxHeight < _scrollBelow;
          final column = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: toolbar,
              ),
              if (alerts != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: alerts,
                ),
              if (!scrolls)
                Expanded(child: _plotArea())
              else
                SizedBox(
                  height: max(plots.length, 1) * _scrollingPlotHeight,
                  child: _plotArea(),
                ),
              _cardRow(),
            ],
          );
          return scrolls ? SingleChildScrollView(child: column) : column;
        },
      ),
    );
  }

  Widget _plotArea() {
    if (plots.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
              'Add units with the tiles below, then connect to see live plots.',
              textAlign: TextAlign.center),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        // Share the height equally; scroll only if the plots would get
        // too small to read. A Column (not a lazy list) keeps every
        // plot's history while off screen.
        final height = max(box.maxHeight / plots.length, _minPlotHeight);
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final plot in plots)
                SizedBox(key: plot.key, height: height, child: plot),
            ],
          ),
        );
      },
    );
  }

  Widget _cardRow() {
    return LayoutBuilder(
      builder: (context, box) {
        final width = (box.maxWidth - 10) / _cardsPerRow;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(5, 4, 5, 8),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final card in cards)
                  SizedBox(key: card.key, width: width, child: card),
              ],
            ),
          ),
        );
      },
    );
  }
}
