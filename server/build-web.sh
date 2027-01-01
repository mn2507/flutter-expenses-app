#!/bin/sh
# Builds the web app and puts it where the server serves files from, together
# with the text recognition that reads receipts in the browser.
set -e
cd "$(dirname "$0")"

(cd .. && flutter build web --release --wasm --no-web-resources-cdn --dart-define=GOOGLE_SYNC=true)

rm -rf public
cp -R ../build/web public
rm -f public/flutter_service_worker.js

# The models that read receipts stay where they are from one version to the next.
mkdir public/ocr
mv public/assets/assets/ocr/*.onnx public/ocr/

# The files of the app itself go in a folder named after what is in them, so
# browsers can keep them until there is a new version (see web/_headers).
mkdir public/app
mv public/main.dart.* public/canvaskit public/assets public/app/
version=$(cd public/app && find . -type f | LC_ALL=C sort | xargs shasum -a 256 | shasum -a 256 | cut -c1-12)
mkdir public/v
mv public/app "public/v/$version"
sed -i.bak "s|^const files = '';|const files = '/v/$version/';|" public/flutter_bootstrap.js
rm public/flutter_bootstrap.js.bak
grep -q "/v/$version/" public/flutter_bootstrap.js

cp node_modules/onnxruntime-web/dist/ort.wasm.min.js node_modules/onnxruntime-web/dist/ort-wasm-simd-threaded.mjs \
	node_modules/onnxruntime-web/dist/ort-wasm-simd-threaded.wasm public/ocr/
