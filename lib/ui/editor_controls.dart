part of 'editor_page.dart';

/// 编辑页：右侧设置栏。
extension _ControlsPart on _EditorPageState {
  Widget _ratioChips() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _chips('比例', [for (final g in aspectGroups) (g, g)], _aspectGroup, (v) => _aspectGroup = v),
      _chips(
        _aspect.platformSize == null ? '' : '平台推荐 ${_aspect.platformSize}（导出仍保持原图像素）',
        [for (final a in aspectPresets.where((a) => a.group == _aspectGroup)) (a, a.label)],
        _aspect,
        (v) => _aspect = v,
      ),
    ],
  );

  Widget _fitChips() => _chips(
    '照片放进格子的方式',
    const [
      ((FitMode.crop, FillBackground.solid), '裁切铺满'),
      ((FitMode.fill, FillBackground.solid), '完整 + 纯色'),
      ((FitMode.fill, FillBackground.blur), '完整 + 模糊'),
    ],
    (_fit, _fit == FitMode.crop ? FillBackground.solid : _bg),
    (v) {
      _fit = v.$1;
      _bg = v.$2;
    },
  );

  /// 模糊卡片 / 完整 + 模糊 时显示模糊度滑块；松手时记住。
  Widget _blurSlider() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _label('模糊度 ${(_blur * 100).round()}%'),
      Slider(
        value: _blur,
        min: 0.2,
        max: 3,
        divisions: 28,
        onChanged: (v) => _update(() => _blur = v),
        onChangeEnd: AppSettings.setBlurStrength,
      ),
    ],
  );

  bool get _usesBlur => _frame == FrameStyle.blurCard || (!_aspect.isOriginal && _fit == FitMode.fill && _bg == FillBackground.blur);

  Widget _label(String t) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Text(t, style: Theme.of(context).textTheme.titleSmall),
  );

  /// 印框页：单张照片加框 + 拍摄参数。上面只放边框和比例，文字相关的设置都收在“拍摄参数”里。
  Widget _frameControls() {
    final cur = _current;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _chips(
          '印框样式',
          const [
            (FrameStyle.exifBar, '参数栏'),
            (FrameStyle.polaroid, '拍立得'),
            (FrameStyle.blurCard, '模糊卡片'),
            (FrameStyle.even, '等宽边'),
            (FrameStyle.none, '无框'),
          ],
          _frame,
          (v) {
            _frame = v;
            _captionAlign = null;
          },
          help: '参数栏：底部一条信息栏，左边机身镜头、右边参数日期。\n拍立得：底边加厚，参数居中。\n模糊卡片：原图模糊做背景，照片带圆角阴影。\n无框：也可以印参数（放照片下方或叠在照片上）。',
        ),
        if (_frame != FrameStyle.blurCard &&
            (_frame != FrameStyle.none || (!_aspect.isOriginal && _fit == FitMode.fill)))
          ColorField(
            label: _frame == FrameStyle.none ? '底色' : '边框颜色',
            value: _frameColor,
            onChanged: (v) => _update(() => _frameColor = v ?? _frameColor),
          ),
        if (_frame != FrameStyle.none) ...[
          _label('边框宽度'),
          Slider(value: _frameWidth, min: 0.01, max: 0.12, onChanged: (v) => _update(() => _frameWidth = v)),
          _label(_corner == 0 ? '照片圆角：直角' : '照片圆角'),
          Slider(value: _corner, min: 0, max: 0.04, onChanged: (v) => _update(() => _corner = v < 0.002 ? 0 : v)),
        ],
        if (_frame == FrameStyle.blurCard) _blurSlider(),
        _ratioChips(),
        if (!_aspect.isOriginal) ...[
          _fitChips(),
          if (_frame != FrameStyle.blurCard && _usesBlur) _blurSlider(),
          if (_fit == FitMode.crop) Text('在预览上拖动照片可以调整裁切位置，滚轮 / 双指缩放。', style: Theme.of(context).textTheme.bodySmall),
        ],
        Text('预览候选区里当前点中的照片；导出会把所有勾选的照片各自加框（共 ${_selected.length} 张）。', style: Theme.of(context).textTheme.bodySmall),
        const Divider(height: 24),
        if (cur == null)
          const Text('导入照片后可在这里编辑拍摄参数和预设。')
        else
          ShotInfoPanel(
            photoKey: cur.path,
            info: cur.info,
            hasExif: cur.hasExif,
            onChanged: (v) => _update(() => cur.info = v),
            printInfo: cur.printInfo,
            onPrintChanged: (v) => _update(() => cur.printInfo = v),
            lines: _lines,
            onLinesChanged: (l) {
              _update(() => _lines = l);
              AppSettings.setCaptionLines(l);
            },
            styleControls: _captionStyleControls(),
            onApplyToAll: () => _update(() {
              for (final p in _selected) {
                if (!identical(p, cur)) p.info = cur.info;
              }
              _toast('已把当前参数应用到 ${_selected.length} 张照片');
            }),
          ),
      ],
    );
  }

  /// 文字样式：位置、大小、字体、颜色、品牌 Logo。
  Widget _captionStyleControls() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (_frame == FrameStyle.none) ...[
        _chips(
          '参数放在',
          const [
            (CaptionPlace.below, '照片下方'),
            (CaptionPlace.overlayBottom, '叠在照片上（底部）'),
            (CaptionPlace.overlayTop, '叠在照片上（顶部）'),
          ],
          _captionPlace,
          (v) => _captionPlace = v,
          help: '放在照片下方会加一条文字带；叠在照片上不改变照片尺寸，白字带阴影。',
        ),
        if (_captionPlace == CaptionPlace.below && _aspect.isOriginal)
          ColorField(
            label: '文字带底色',
            value: _frameColor,
            onChanged: (v) => _update(() => _frameColor = v ?? _frameColor),
          ),
      ],
      _chips(
        '对齐',
        [
          if (_frame == FrameStyle.exifBar || _frame == FrameStyle.none) (CaptionAlign.split, '左右两侧'),
          (CaptionAlign.left, '靠左'),
          (CaptionAlign.center, '居中'),
          (CaptionAlign.right, '靠右'),
        ],
        _captionAlign ?? (_frame == FrameStyle.exifBar ? CaptionAlign.split : CaptionAlign.center),
        (v) => _captionAlign = v,
      ),
      _label('文字大小'),
      Slider(
        value: _textScale,
        min: 0.5,
        max: 2.5,
        divisions: 20,
        label: '${(_textScale * 100).round()}%',
        onChanged: (v) => _update(() => _textScale = v),
      ),
      _chips('字体（镜头 / 型号 / 参数）', captionFonts, _textFont, (v) => _textFont = v),
      ColorField(
        label: '文字颜色',
        value: _textColor,
        allowAuto: true,
        presets: const [Color(0xFFFFFFFF), Color(0xFF1E1E1E), Color(0xFF8A8A8A), Color(0xFFF08A24), Color(0xFFB8945A)],
        onChanged: (v) => _update(() => _textColor = v),
      ),
      OutlinedButton.icon(
        onPressed: _manageLogos,
        icon: const Icon(Icons.branding_watermark_outlined),
        label: const Text('品牌 Logo（机身 / 胶卷）'),
      ),
    ],
  );

  Widget _numField(String label, num value, ValueChanged<num> onChanged, {bool integer = false}) => SizedBox(
    width: 72,
    child: TextFormField(
      key: ValueKey('$label-$value'),
      initialValue: integer
          ? value.toInt().toString()
          : (value == value.roundToDouble() ? value.toInt().toString() : value.toString()),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: label, isDense: true, border: const OutlineInputBorder()),
      onFieldSubmitted: (t) {
        final v = num.tryParse(t);
        if (v != null && v > 0 && (!integer || (v >= 1 && v <= 10))) _update(() => onChanged(v));
      },
    ),
  );

  /// 拼图页。
  Widget _collageControls() {
    final count = _slotCount;
    final filled = _slotPhotos.where((p) => p != null).length;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SegmentedButton<CollageKind>(
          segments: const [
            ButtonSegment(value: CollageKind.template, label: Text('模板')),
            ButtonSegment(value: CollageKind.grid, label: Text('自由网格')),
            ButtonSegment(value: CollageKind.stack, label: Text('纯拼接')),
          ],
          selected: {_kind},
          onSelectionChanged: (v) => _update(() {
            _kind = v.first;
            _activeSlot = null;
            // 自由网格、纯拼接默认不要任何边框和分割线。
            if (_kind != CollageKind.template) {
              _dividers = false;
              _outerBorder = 0;
            }
          }),
        ),
        const SizedBox(height: 16),
        if (_kind == CollageKind.stack) ...[
          Text('每张照片保持自己的比例，不裁切，按顺序排成一列；默认没有边框。', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('上下拼'), icon: Icon(Icons.view_agenda_outlined)),
              ButtonSegment(value: false, label: Text('左右拼'), icon: Icon(Icons.view_column_outlined)),
            ],
            selected: {_stackVertical},
            onSelectionChanged: (v) => _update(() => _stackVertical = v.first),
          ),
          const SizedBox(height: 14),
        ] else if (_free) ...[
          _label('整体比例（宽 : 高）'),
          Row(
            children: [
              _numField('宽', _freeW, (v) => _freeW = v.toDouble()),
              const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text(':')),
              _numField('高', _freeH, (v) => _freeH = v.toDouble()),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (w, h) in const [(1.0, 1.0), (3.0, 4.0), (4.0, 5.0), (9.0, 16.0), (16.0, 9.0), (3.0, 2.0)])
                ActionChip(
                  label: Text('${w.toInt()}:${h.toInt()}'),
                  onPressed: () => _update(() {
                    _freeW = w;
                    _freeH = h;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 14),
          _label('几行几列'),
          Row(
            children: [
              _numField('行', _freeRows, (v) => _freeRows = v.toInt(), integer: true),
              const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('×')),
              _numField('列', _freeCols, (v) => _freeCols = v.toInt(), integer: true),
            ],
          ),
          const SizedBox(height: 4),
          Text('输入后按回车生效。默认不留白边，分割线可在下面打开。', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 14),
        ] else ...[
          _label('模板'),
          Wrap(
            spacing: 6,
            children: [
              for (final c in templateCategories)
                ChoiceChip(
                  label: Text(c),
                  selected: c == _templateCategory,
                  onSelected: (_) => _update(() => _templateCategory = c),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final tpl in collageTemplates.where((x) => x.category == _templateCategory))
                _TemplateCard(
                  template: tpl,
                  selected: identical(tpl, _template),
                  onTap: () => _update(() => _template = tpl),
                ),
            ],
          ),
          const SizedBox(height: 8),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('推荐组合（模板 + 平台比例）'),
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final r in collageRecipes)
                    Tooltip(
                      message: r.note ?? '',
                      child: ActionChip(
                        label: Text(r.label),
                        onPressed: () => _update(() {
                          _template = r.template;
                          _templateCategory = r.template.category;
                          _aspectGroup = r.aspectGroup;
                          _aspect = aspectPresets.firstWhere(
                            (a) => a.group == r.aspectGroup && a.label == r.aspectLabel,
                          );
                          _fit = FitMode.crop;
                        }),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
            ],
          ),
          _ratioChips(),
        ],
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('照片之间的分割线'),
          value: _dividers,
          onChanged: (v) => _update(() => _dividers = v),
        ),
        if (_dividers) ...[Slider(value: _gap, min: 0.002, max: 0.06, onChanged: (v) => _update(() => _gap = v))],
        _label('外边框'),
        Slider(value: _outerBorder, min: 0, max: 0.1, onChanged: (v) => _update(() => _outerBorder = v)),
        if (_dividers || _outerBorder > 0 || (_kind == CollageKind.template && !_aspect.isOriginal))
          ColorField(
            label: '分割线 / 边框颜色',
            value: _dividerColor,
            onChanged: (v) => _update(() => _dividerColor = v ?? _dividerColor),
          ),
        if (_kind != CollageKind.stack) _fitChips(),
        if (_kind != CollageKind.stack && _fit == FitMode.fill && _bg == FillBackground.blur) _blurSlider(),
        const Divider(height: 24),
        _label('照片顺序'),
        Text(
          '• 在候选区按顺序点照片，依次放进格子 1、2、3…，再点一次取出\n'
          '• 把候选区的照片拖到某个格子上放进去\n'
          '• 在画布上把一个格子拖到另一个格子上松手，两张交换\n'
          '• 在格子里小范围拖动，调整这张照片的裁切位置；鼠标滚轮 / 双指捏合放大缩小（“裁切铺满”时）\n'
          '• 拿掉格子里的照片：点格子右上角 ×、右键（iPhone 长按）、选中格子按 Delete，或把它拖出画布松手',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        Text('已放 $filled / $count 格', style: Theme.of(context).textTheme.bodySmall),
        Wrap(
          spacing: 8,
          children: [
            TextButton(
              onPressed: () => _update(() {
                _slotPhotos = List<PhotoItem?>.filled(count, null);
                _activeSlot = null;
                _autoFill();
              }),
              child: const Text('按候选区顺序重新填充'),
            ),
            TextButton(
              onPressed: () => _update(() {
                _slotPhotos = List<PhotoItem?>.filled(count, null);
                _activeSlot = null;
              }),
              child: const Text('清空格子'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _splitControls() {
    final img = _current?.image;
    String tileInfo = '';
    if (img != null) {
      final p = _current!;
      final t = _tileSize(p);
      tileInfo =
          '原图 ${p.origWidth}×${p.origHeight}，每张 ${t.width}×${t.height} 像素（直接取原图像素）'
          '${_useCpuSplit(p) ? '\n超大图：导出时在后台按原文件全分辨率切' : ''}';
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _chips(
          '切成',
          const [((1, 1), '只裁切 1 张'), ((3, 3), '3×3 九宫格'), ((3, 1), '1 行 3 张'), ((3, 2), '2 行 3 张'), ((2, 2), '2×2')],
          _splitGrid,
          (v) => _splitGrid = v,
        ),
        Row(
          children: [
            const Text('自定义：'),
            _numField('行', _splitGrid.$2, (v) => _splitGrid = (_splitGrid.$1, v.toInt()), integer: true),
            const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('×')),
            _numField('列', _splitGrid.$1, (v) => _splitGrid = (v.toInt(), _splitGrid.$2), integer: true),
          ],
        ),
        const SizedBox(height: 14),
        Text('每张比例', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 6),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('原图比例（不裁切）')),
            ButtonSegment(value: false, label: Text('指定比例')),
          ],
          selected: {_splitOriginal},
          onSelectionChanged: (v) => _update(() => _splitOriginal = v.first),
        ),
        const SizedBox(height: 8),
        if (_splitOriginal)
          Text('整张原图按上面的行列平均切开，不裁掉任何部分，每张的比例跟着原图走（比如 1 行 4 列就是竖着切成 4 条）。', style: Theme.of(context).textTheme.bodySmall)
        else ...[
          _chips(
            '',
            const [
              ((1.0, 1.0), '1:1'),
              ((3.0, 4.0), '3:4'),
              ((4.0, 5.0), '4:5'),
              ((3.0, 2.0), '3:2'),
              ((16.0, 9.0), '16:9'),
              ((9.0, 16.0), '9:16'),
              ((65.0, 24.0), 'XPan 65:24'),
            ],
            _splitCell,
            (v) => _splitCell = v,
          ),
          Row(
            children: [
              const Text('自定义：'),
              _numField('宽', _splitCell.$1, (v) => _splitCell = (v.toDouble(), _splitCell.$2)),
              const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text(':')),
              _numField('高', _splitCell.$2, (v) => _splitCell = (_splitCell.$1, v.toDouble())),
            ],
          ),
          const SizedBox(height: 4),
          Text('输入后按回车生效，最多 10×10。', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 14),
          Text('切割区域', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4),
          const Text('在预览图上拖动选择位置，滚轮或下面的滑块调整大小。', style: TextStyle(fontSize: 12)),
          Slider(
            value: _splitZoom,
            min: 0.2,
            max: 1,
            label: '${(_splitZoom * 100).round()}%',
            divisions: 80,
            onChanged: (v) => _update(() => _splitZoom = v),
          ),
          TextButton.icon(
            onPressed: () => _update(() {
              _splitFocus = Offset.zero;
              _splitZoom = 1;
            }),
            icon: const Icon(Icons.center_focus_strong_outlined),
            label: const Text('重置为居中最大'),
          ),
        ],
        const SizedBox(height: 8),
        if (tileInfo.isNotEmpty) Text(tileInfo, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 4),
        Text('使用候选区里当前选中的照片，按从左到右、从上到下编号导出。', style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 16),
        FilledButton.tonalIcon(
          onPressed: img == null || _busy ? null : _splitToTray,
          icon: const Icon(Icons.input),
          label: const Text('加入候选区（不导出，可直接拿去拼图）'),
        ),
      ],
    );
  }
}
