import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const cosov =
      'https://upos-sz-mirrorcosov.bilivideo.com/upgcxcode/01/video.m4s'
      '?os=cosovbv&upsig=cosov-signature';
  const akamai =
      'https://upos-hz-mirrorakam.akamaized.net/upgcxcode/01/video.m4s'
      '?os=akam&upsig=akamai-signature&hdnts=exp%3D123~hmac%3Dabc&x=one%2btwo';
  const mcdn = 'https://example.mcdn.bilivideo.cn:4483/v1/resource/video.m4s';
  const mcdnUpgcxcode =
      'https://xy123x45x67x89xy.mcdn.bilivideo.cn:4483/upgcxcode/01/audio.m4s'
      '?os=mcdn&upsig=mcdn-signature';
  const mcdnUpgcxcodeHttp =
      'http://xy123x45x67x89xy.mcdn.bilivideo.cn:4483/upgcxcode/01/audio.m4s'
      '?os=mcdn&upsig=mcdn-signature';

  setUp(() {
    VideoUtils.cdnService = CDNService.akamai;
    VideoUtils.disableAudioCDN = false;
  });

  test('Akamai selects its signed backup without changing any bytes', () {
    expect(VideoUtils.getCdnUrl([cosov, akamai]), akamai);
  });

  test('Akamai keeps a signed primary URL', () {
    expect(VideoUtils.getCdnUrl([akamai, cosov]), akamai);
  });

  test('Akamai finds its backup after a relay URL', () {
    expect(VideoUtils.getCdnUrl([mcdn, cosov, akamai]), akamai);
  });

  test('missing Akamai backup preserves the original primary URL', () {
    expect(VideoUtils.getCdnUrl([cosov]), cosov);
    expect(VideoUtils.getCdnUrl([mcdn, cosov]), mcdn);
  });

  test('Akamai selects the signed audio backup too', () {
    expect(VideoUtils.getCdnUrl([cosov, akamai], isAudio: true), akamai);
  });

  test('disabled audio CDN still keeps the original audio mirror', () {
    VideoUtils.disableAudioCDN = true;
    expect(VideoUtils.getCdnUrl([cosov, akamai], isAudio: true), cosov);
    expect(VideoUtils.getCdnUrl([cosov, akamai]), akamai);
  });

  test('base and backup selection retain their existing behavior', () {
    expect(
      VideoUtils.getCdnUrl([
        mcdn,
        cosov,
        akamai,
      ], defaultCDNService: CDNService.baseUrl),
      mcdn,
    );
    expect(
      VideoUtils.getCdnUrl([
        mcdn,
        cosov,
        akamai,
      ], defaultCDNService: CDNService.backupUrl),
      cosov,
    );
  });

  test('other configured mirrors retain their existing behavior', () {
    expect(
      VideoUtils.getCdnUrl([cosov, akamai], defaultCDNService: CDNService.ali),
      Uri.parse(cosov).replace(host: CDNService.ali.host).toString(),
    );
  });

  test('Akamai hostname must match exactly', () {
    const lookalike =
        'https://upos-hz-mirrorakam.akamaized.net.example.com/video.m4s';
    expect(VideoUtils.getCdnUrl([cosov, lookalike, akamai]), akamai);
    expect(VideoUtils.getCdnUrl([cosov, lookalike]), cosov);
  });

  test('MCDN upgcxcode URL drops non-standard port for custom CDN', () {
    expect(
      VideoUtils.getCdnUrl(
        [mcdnUpgcxcode],
        defaultCDNService: CDNService.alio1,
      ),
      'https://upos-sz-mirroralio1.bilivideo.com/upgcxcode/01/audio.m4s'
      '?os=mcdn&upsig=mcdn-signature',
    );
  });

  test('MCDN upgcxcode URL drops non-standard port under backupUrl', () {
    expect(
      VideoUtils.getCdnUrl(
        [mcdnUpgcxcode],
        defaultCDNService: CDNService.backupUrl,
      ),
      'https://upos-sz-mirrorali.bilivideo.com/upgcxcode/01/audio.m4s'
      '?os=mcdn&upsig=mcdn-signature',
    );
  });

  test(
    'HTTP MCDN upgcxcode URL upgrades to HTTPS default port with query intact',
    () {
      expect(
        VideoUtils.getCdnUrl(
          [mcdnUpgcxcodeHttp],
          defaultCDNService: CDNService.coso1,
        ),
        'https://upos-sz-mirrorcoso1.bilivideo.com/upgcxcode/01/audio.m4s'
        '?os=mcdn&upsig=mcdn-signature',
      );
    },
  );

  test('normal mirror after MCDN upgcxcode URL is still preferred', () {
    expect(
      VideoUtils.getCdnUrl(
        [mcdnUpgcxcode, cosov],
        defaultCDNService: CDNService.backupUrl,
      ),
      cosov,
    );
    expect(
      VideoUtils.getCdnUrl(
        [mcdnUpgcxcode, cosov],
        defaultCDNService: CDNService.coso1,
      ),
      Uri.parse(cosov).replace(host: CDNService.coso1.host).toString(),
    );
  });

  test('MCDN /v1/resource proxy preserves embedded non-standard port', () {
    expect(
      VideoUtils.getCdnUrl([mcdn], defaultCDNService: CDNService.alio1),
      Uri(
        scheme: 'https',
        host: 'proxy-tf-all-ws.bilivideo.com',
        queryParameters: {'url': mcdn},
      ).toString(),
    );
  });
}
