import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../ble/packet_parser.dart';

/// Rolling plot of one unit's acceleration magnitude.
///
/// Samples arrive at about 50 Hz per unit, so they are buffered and the chart
/// is repainted at 10 Hz rather than once per sample.
class UnitPlot extends StatefulWidget {
  final String unitId;

  /// Where the unit is worn, or null.
  final String? location;
  final Color color;
  final Stream<ImuSample> samples;
  final VoidCallback? onTap;

  const UnitPlot({
    super.key,
    required this.unitId,
    required this.color,
    required this.samples,
    this.onTap,
    this.location,
  });

  @override
  State<UnitPlot> createState() => _UnitPlotState();
}

class _UnitPlotState extends State<UnitPlot> {
  static const int _window = 250; // about 5 s at 50 Hz
  static const double _maxG = 4.0;
  static const Duration _staleAfter = Duration(milliseconds: 1500);

  final List<double> _values = [];
  final Stopwatch _sinceLast = Stopwatch();
  StreamSubscription<ImuSample>? _subscription;
  Timer? _repaint;
  bool _dirty = false;
  bool _stale = false;

  @override
  void initState() {
    super.initState();
    _listen();
    _repaint = Timer.periodic(const Duration(milliseconds: 100), (_) {
      final stale = _values.isNotEmpty && _sinceLast.elapsed > _staleAfter;
      if (!_dirty && stale == _stale) return;
      setState(() {
        _dirty = false;
        _stale = stale;
      });
    });
  }

  void _listen() {
    _subscription = widget.samples.listen((sample) {
      _values.add(sample.accelMagnitude);
      if (_values.length > _window) _values.removeAt(0);
      _sinceLast
        ..reset()
        ..start();
      _dirty = true;
    });
  }

  @override
  void didUpdateWidget(UnitPlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.samples != widget.samples) {
      _subscription?.cancel();
      _values.clear();
      _listen();
    }
  }

  @override
  void dispose() {
    _repaint?.cancel();
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.circle, size: 10, color: widget.color),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      [
                        widget.unitId,
                        if (widget.location != null) widget.location!,
                        'accel (g)',
                      ].join('  '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.labelLarge,
                    ),
                  ),
                  if (_stale)
                    Text('No data',
                        style: text.labelLarge?.copyWith(color: Colors.red))
                  else if (_values.isNotEmpty)
                    Text('${_values.last.toStringAsFixed(2)} g',
                        style: text.labelLarge),
                ],
              ),
              const SizedBox(height: 4),
              Expanded(child: _chart()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chart() {
    if (_values.isEmpty) {
      return const Center(child: Text('Waiting for data...'));
    }
    return LineChart(
      duration: Duration.zero,
      LineChartData(
        minX: 0,
        maxX: (_window - 1).toDouble(),
        minY: 0,
        maxY: _maxG,
        clipData: const FlClipData.all(),
        titlesData: const FlTitlesData(
          topTitles: AxisTitles(),
          rightTitles: AxisTitles(),
          bottomTitles: AxisTitles(),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              interval: 2,
              reservedSize: 24,
            ),
          ),
        ),
        gridData: const FlGridData(drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        lineTouchData: const LineTouchData(enabled: false),
        lineBarsData: [
          LineChartBarData(
            spots: [
              for (var i = 0; i < _values.length; i++)
                FlSpot(i.toDouble(), _values[i]),
            ],
            color: widget.color,
            barWidth: 1.5,
            dotData: const FlDotData(show: false),
          ),
        ],
      ),
    );
  }
}
