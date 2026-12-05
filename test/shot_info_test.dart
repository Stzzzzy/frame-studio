import 'package:flutter_test/flutter_test.dart';
import 'package:frame_studio/core/brand_style.dart';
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

  test('识别品牌并拆出型号', () {
    final a = splitBrand('SONY ILCE-7CM2', cameraBrands);
    expect(a.brand?.key, 'sony');
    expect(a.rest, 'ILCE-7CM2');
    final b = splitBrand('Hasselblad X2D 100C', cameraBrands);
    expect(b.brand?.key, 'hasselblad');
    expect(b.rest, 'X2D 100C');
    final f = splitBrand('Kodak Portra 400', filmBrands);
    expect(f.brand?.key, 'kodak');
    expect(f.rest, 'Portra 400');
    expect(splitBrand('Some Camera', cameraBrands).brand, isNull);
  });
}
