import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

void main() {
  test('istanti distribuiti', () {
    final i = FotogrammiVideo.istanti(const Duration(seconds: 30));
    expect(i.length, 8);
    expect(i.first, 500);
    expect(i.last, 29500);
    expect(FotogrammiVideo.istanti(const Duration(milliseconds: 2500)).length, 2);
    expect(FotogrammiVideo.istanti(const Duration(milliseconds: 800)), [400]);
    expect(FotogrammiVideo.nota('gita.mov', const Duration(seconds: 75), [500, 74500]), contains('durata 1:15'));
  });
}
