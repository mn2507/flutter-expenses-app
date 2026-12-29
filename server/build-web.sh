#!/bin/sh
# Builds the web app and puts it where the server serves files from, together
# with the text recognition that reads receipts in the browser.
set -e
cd "$(dirname "$0")"

(cd .. && flutter build web --release --wasm --no-web-resources-cdn --dart-define=GOOGLE_SYNC=true)

rm -rf public
cp -R ../build/web public
rm -f public/flutter_service_worker.js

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

mkdir public/ocr
cp node_modules/tesseract.js/dist/tesseract.min.js node_modules/tesseract.js/dist/worker.min.js public/ocr/
cp node_modules/tesseract.js-core/tesseract-core*lstm.wasm.js public/ocr/
cp node_modules/@tesseract.js-data/eng/4.0.0_best_int/eng.traineddata.gz public/ocr/
