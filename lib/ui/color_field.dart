import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 颜色选择：常用色 + 最近用过 + 自定义（十六进制 / 色相饱和度亮度滑块）。
/// [allowAuto] 时多一个“自动”（value 为 null）。
class ColorField extends StatefulWidget {
  const ColorField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.presets = defaultPresets,
    this.allowAuto = false,
  });

  final String label;
  final Color? value;
  final ValueChanged<Color?> onChanged;
  final List<Color> presets;
  final bool allowAuto;

  static const defaultPresets = [
    Color(0xFFFFFFFF),
    Color(0xFFF3EFE6),
    Color(0xFFE8E2D6),
    Color(0xFFBDBDBD),
    Color(0xFF1C1C1C),
    Color(0xFF000000),
  ];

  @override
  State<ColorField> createState() => _ColorFieldState();
}

const _recentKey = 'recent_colors';

/// 所有颜色框共用的“最近用过”（最多 8 个），保存在本机。
final ValueNotifier<List<Color>> recentColors = ValueNotifier([]);
bool _recentLoaded = false;

Future<void> _loadRecent() async {
  if (_recentLoaded) return;
  _recentLoaded = true;
  final p = await SharedPreferences.getInstance();
  recentColors.value = [
    for (final s in p.getStringList(_recentKey) ?? const <String>[])
      if (int.tryParse(s, radix: 16) != null) Color(int.parse(s, radix: 16)),
  ];
}

Future<void> rememberColor(Color c) async {
  final list = [c, ...recentColors.value.where((x) => x.toARGB32() != c.toARGB32())].take(8).toList();
  recentColors.value = list;
  final p = await SharedPreferences.getInstance();
  await p.setStringList(_recentKey, [for (final c in list) c.toARGB32().toRadixString(16).padLeft(8, '0')]);
}

String hexOf(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

Color? parseHex(String s) {
  var t = s.trim().replaceAll('#', '');
  if (t.length == 3) t = t.split('').map((ch) => '$ch$ch').join();
  if (t.length != 6) return null;
  final v = int.tryParse(t, radix: 16);
  return v == null ? null : Color(0xFF000000 | v);
}

class _ColorFieldState extends State<ColorField> {
  @override
  void initState() {
    super.initState();
    _loadRecent();
  }

  void _pick(Color? c) {
    widget.onChanged(c);
    if (c != null && !widget.presets.any((p) => p.toARGB32() == c.toARGB32())) rememberColor(c);
  }

  Widget _swatch(Color c, {String? tip}) {
    final sel = widget.value?.toARGB32() == c.toARGB32();
    return Tooltip(
      message: tip ?? hexOf(c),
      child: InkWell(
        onTap: () => _pick(c),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: c,
            shape: BoxShape.circle,
            border: Border.all(
              color: sel ? Theme.of(context).colorScheme.primary : Colors.grey.shade600,
              width: sel ? 3 : 1,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(widget.label, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(width: 8),
          if (widget.value != null)
            Text(hexOf(widget.value!), style: Theme.of(context).textTheme.bodySmall),
        ]),
        const SizedBox(height: 6),
        ValueListenableBuilder<List<Color>>(
          valueListenable: recentColors,
          builder: (context, recent, _) => Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            if (widget.allowAuto)
              ChoiceChip(
                label: const Text('自动'),
                selected: widget.value == null,
                onSelected: (_) => widget.onChanged(null),
              ),
            for (final c in widget.presets) _swatch(c),
            if (recent.isNotEmpty) ...[
              const SizedBox(width: 4),
              Text('最近', style: Theme.of(context).textTheme.bodySmall),
              for (final c in recent.where((r) => !widget.presets.any((p) => p.toARGB32() == r.toARGB32())))
                _swatch(c),
            ],
            ActionChip(
              avatar: const Icon(Icons.colorize, size: 16),
              label: const Text('自定义'),
              onPressed: () async {
                final c = await showDialog<Color>(
                  context: context,
                  builder: (_) => _ColorDialog(initial: widget.value ?? const Color(0xFFFFFFFF)),
                );
                if (c != null) _pick(c);
              },
            ),
          ]),
        ),
      ]),
    );
  }
}

class _ColorDialog extends StatefulWidget {
  const _ColorDialog({required this.initial});
  final Color initial;
  @override
  State<_ColorDialog> createState() => _ColorDialogState();
}

class _ColorDialogState extends State<_ColorDialog> {
  late HSVColor _hsv = HSVColor.fromColor(widget.initial);
  late final _hex = TextEditingController(text: hexOf(widget.initial));

  void _set(HSVColor h) => setState(() {
        _hsv = h;
        _hex.text = hexOf(h.toColor());
      });

  Widget _slider(String label, double v, double max, ValueChanged<double> f, List<Color> track) => Row(children: [
        SizedBox(width: 48, child: Text(label)),
        Expanded(
          child: Stack(alignment: Alignment.center, children: [
            Container(
              height: 10,
              margin: const EdgeInsets.symmetric(horizontal: 22),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(5), gradient: LinearGradient(colors: track)),
            ),
            Slider(value: v, max: max, onChanged: f),
          ]),
        ),
      ]);

  @override
  Widget build(BuildContext context) {
    final c = _hsv.toColor();
    return AlertDialog(
      title: const Text('自定义颜色'),
      content: SizedBox(
        width: 380,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: c,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.grey),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: TextField(
                controller: _hex,
                decoration: const InputDecoration(labelText: '十六进制（如 #F3EFE6）', border: OutlineInputBorder()),
                onChanged: (t) {
                  final p = parseHex(t);
                  if (p != null) setState(() => _hsv = HSVColor.fromColor(p));
                },
              ),
            ),
          ]),
          const SizedBox(height: 12),
          _slider('色相', _hsv.hue, 360, (v) => _set(_hsv.withHue(v)), [
            for (var h = 0; h <= 360; h += 60) HSVColor.fromAHSV(1, h.toDouble(), 1, 1).toColor(),
          ]),
          _slider('饱和度', _hsv.saturation, 1, (v) => _set(_hsv.withSaturation(v)),
              [_hsv.withSaturation(0).toColor(), _hsv.withSaturation(1).toColor()]),
          _slider('亮度', _hsv.value, 1, (v) => _set(_hsv.withValue(v)),
              [Colors.black, _hsv.withValue(1).toColor()]),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.pop(context, c), child: const Text('确定')),
      ],
    );
  }
}
