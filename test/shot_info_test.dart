import 'package:flutter_test/flutter_test.dart';
import 'package:frame_studio/core/shot_info.dart';

void main() {
  test('胶片参数生成两行印框文字，ISO 不与胶卷名重复', () {
    const info = ShotInfo(
      camera: 'Leica M6',
      lens: 'Summicron 35mm f/2',
      film: 'Kodak Portra 400',
      aperture: '8',
      shutter: '1/125',
      iso: '400',
    );
    expect(info.toCaption(), 'Leica M6 · Summicron 35mm f/2\nKodak Portra 400 · f/8 1/125s');
  });

  test('空字段不产生多余分隔符', () {
    expect(const ShotInfo(camera: 'Nikon FM2').toCaption(), 'Nikon FM2');
    expect(const ShotInfo().isEmpty, isTrue);
  });
}
