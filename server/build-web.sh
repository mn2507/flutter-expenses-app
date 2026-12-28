#!/bin/sh
# Builds the web app and puts it where the server serves files from, together
# with the text recognition that reads receipts in the browser.
set -e
cd "$(dirname "$0")"

(cd .. && flutter build web --release --no-web-resources-cdn --dart-define=GOOGLE_SYNC=true)

rm -rf public
cp -R ../build/web public
rm -f public/flutter_service_worker.js

mkdir public/ocr
cp node_modules/tesseract.js/dist/tesseract.min.js node_modules/tesseract.js/dist/worker.min.js public/ocr/
cp node_modules/tesseract.js-core/tesseract-core*lstm.wasm.js public/ocr/
cp node_modules/@tesseract.js-data/eng/4.0.0_best_int/eng.traineddata.gz public/ocr/
