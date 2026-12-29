// Flutter's own start-up script without its service worker, which would take
// the place of sw.js.
{{flutter_js}}
{{flutter_build_config}}
// Where this version's files are. server/build-web.sh fills it in.
const files = '';
_flutter.loader.load({
  config: files ? { entrypointBaseUrl: files, assetBase: files, canvasKitBaseUrl: files + 'canvaskit/' } : {},
});
