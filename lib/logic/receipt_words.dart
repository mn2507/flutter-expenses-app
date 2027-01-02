part of 'receipt_parser.dart';

// The rules for reading a receipt are written for English labels. What the
// labels of other languages mean is put in their place first, in a copy of the
// text that is only used to tell the lines apart.

/// Languages that put no spaces between words.
const _wordsInside = <String, String>{
  // Chinese and Japanese.
  '实付金额': 'grand total', '实付': 'grand total', '實付': 'grand total', '实收金额': 'grand total', //
  '应付金额': 'total', '应付': 'total', '應付': 'total', '应收': 'total',
  '合计': 'total', '合計': 'total', '总计': 'total', '總計': 'total', '総計': 'total', '总额': 'total', '總額': 'total',
  '总金额': 'total', '總金額': 'total', '小计': 'subtotal', '小計': 'subtotal',
  '商品总数': 'qty', '总数量': 'qty', '数量': 'qty', '數量': 'qty', '件数': 'qty', '点数': 'qty', '買上点数': 'qty',
  '服务费': 'service charge', '服務費': 'service charge', 'サービス料': 'service charge',
  '税率': 'tax rate', '対象': 'taxable', '税込': 'incl', '税抜': 'excl', '消費税': 'tax', '税': 'tax', '稅': 'tax',
  '折扣': 'discount', '优惠': 'discount', '優惠': 'discount', '减免': 'discount', '値引': 'discount', '割引': 'discount',
  '现金': 'cash', '現金': 'cash', 'お預かり': 'cash', 'お預り': 'cash', '預り': 'cash', '预收': 'cash', '实收': 'cash',
  '找零': 'change', '找续': 'change', '找續': 'change', '找贖': 'change', 'お釣り': 'change', 'お釣': 'change',
  'おつり': 'change', '釣銭': 'change',
  '微信支付': 'card', '支付宝': 'card', '信用卡': 'card', '银行卡': 'card', 'クレジット': 'card', 'カード': 'card',
  '收银员': 'cashier', '收銀員': 'cashier', '担当': 'cashier', 'レジ': 'cashier', '日期': 'date', '时间': 'time', '時間': 'time',
  '电话': 'tel', '電話': 'tel', '地址': 'address', '品名': 'item', '商品名': 'item', '单价': 'price', '單價': 'price', '単価': 'price',
  '金额': 'amount', '金額': 'amount', '谢谢': 'thank', '謝謝': 'thank', '欢迎': 'welcome', '歡迎': 'welcome',
  'ありがとう': 'thank', 'いらっしゃい': 'welcome', '桌号': 'table', '桌號': 'table', '人数': 'pax', '人數': 'pax',
  '发票': 'invoice', '發票': 'invoice', '領収': 'receipt', '收据': 'receipt', '收據': 'receipt', 'レシート': 'receipt',
  '会员': 'member', '會員': 'member', '余额': 'balance', '餘額': 'balance', '残高': 'balance', 'ポイント': 'points', '积分': 'points',
  '订单': 'order', '訂單': 'order', '单号': 'order', '單號': 'order', '注文': 'order', '登録番号': 'reg',
  // Korean.
  '합계': 'total', '총액': 'total', '총계': 'total', '총금액': 'total', '결제금액': 'grand total', '받을금액': 'grand total',
  '소계': 'subtotal', '공급가액': 'taxable', '과세': 'taxable', '부가가치세': 'tax', '부가세': 'tax', '할인': 'discount',
  '현금': 'cash', '받은금액': 'cash', '받은돈': 'cash', '카드': 'card', '거스름돈': 'change', '거스름': 'change',
  '영수증': 'receipt', '전화': 'tel', '주소': 'address', '수량': 'qty', '단가': 'price', '금액': 'amount', '상품명': 'item',
  '품명': 'item', '주문': 'order', '봉사료': 'service charge', '날짜': 'date', '일시': 'date', '사업자': 'reg', '포인트': 'points',
  '감사합니다': 'thank', '테이블': 'table', '계산원': 'cashier',
  // Thai.
  'ยอดสุทธิ': 'grand total',
  'รวมทั้งสิ้น': 'grand total',
  'รวมเงิน': 'total',
  'ยอดรวม': 'total',
  'รวม': 'total',
  'เงินสด': 'cash',
  'เงินทอน': 'change',
  'ภาษี': 'tax',
  'ส่วนลด': 'discount', //
  'วันที่': 'date', 'จำนวน': 'qty', 'ราคา': 'price', 'ใบเสร็จ': 'receipt', 'โทร': 'tel', 'ขอบคุณ': 'thank',
  // Arabic.
  'المجموع الفرعي': 'subtotal', 'الإجمالي': 'total', 'الاجمالي': 'total', 'إجمالي': 'total', 'اجمالي': 'total',
  'المجموع': 'total',
  'مجموع': 'total',
  'ضريبة': 'tax',
  'الضريبة': 'tax',
  'نقدا': 'cash',
  'نقدي': 'cash',
  'الباقي': 'change',
  'خصم': 'discount',
  'التاريخ': 'date',
  'تاريخ': 'date',
  'الكمية': 'qty',
  'السعر': 'price',
  'فاتورة': 'invoice',
  'شكرا': 'thank',
};

/// Languages that do, so that only whole words count.
const _wordsAlone = <String, String>{
  // Malay and Indonesian.
  'jumlah kecil': 'subtotal', 'harga jual': 'subtotal', 'jumlah besar': 'grand total', //
  'jumlah keseluruhan': 'grand total', 'jumlah perlu dibayar': 'grand total', 'total bayar': 'grand total',
  'total belanja': 'grand total', 'jumlah': 'total', 'tunai': 'cash', 'bayar': 'paid', 'kembalian': 'change',
  'kembali': 'change', 'baki': 'change', 'pajak': 'tax', 'cukai': 'tax', 'ppn': 'tax', 'pb1': 'tax', 'pb 1': 'tax',
  'diskon': 'discount', 'diskaun': 'discount', 'potongan': 'discount', 'hemat': 'discount', 'pembulatan': 'rounding',
  'pelarasan penggenapan': 'rounding', 'penggenapan': 'rounding', 'kasir': 'cashier', 'juruwang': 'cashier',
  'tanggal': 'date',
  'tgl': 'date',
  'tarikh': 'date',
  'masa': 'time',
  'harga': 'price',
  'biaya layanan': 'service charge',
  'caj perkhidmatan': 'service charge',
  'meja': 'table',
  'terima kasih': 'thank',
  'struk': 'receipt',
  'resit': 'receipt',
  'faktur': 'invoice',
  'invois': 'invoice',
  'jl': 'jalan',
  'kartu': 'card',
  'kad': 'card',
  'telp': 'tel',
  'telepon': 'tel',
  'kuantiti': 'qty', 'jml': 'qty', 'alamat': 'address', 'nama barang': 'item', 'selamat datang': 'welcome',
  // Hindi and Tamil.
  'कुल राशि': 'grand total', 'कुल योग': 'grand total', 'उप योग': 'subtotal', 'उप-योग': 'subtotal', 'कुल': 'total',
  'योग': 'total', 'कर': 'tax', 'नकद': 'cash', 'नगद': 'cash', 'वापसी': 'change', 'छूट': 'discount', 'दिनांक': 'date',
  'मात्रा': 'qty', 'मूल्य': 'price', 'दर': 'price', 'राशि': 'amount', 'धन्यवाद': 'thank',
  'துணை மொத்தம்': 'subtotal', 'மொத்தம்': 'total', 'ரொக்கம்': 'cash', 'மீதி': 'change', 'வரி': 'tax', 'தேதி': 'date',
  'தள்ளுபடி': 'discount', 'நன்றி': 'thank',
  // European languages and Vietnamese.
  'zwischensumme': 'subtotal', 'sous-total': 'subtotal', 'gesamtbetrag': 'total', 'gesamt': 'total', 'summe': 'total',
  'montant': 'total', 'totale': 'total', 'importe': 'total', 'bar': 'cash', 'espèces': 'cash', 'efectivo': 'cash',
  'contanti': 'cash', 'rückgeld': 'change', 'rendu': 'change', 'cambio': 'change', 'resto': 'change', 'mwst': 'tax',
  'tva': 'tax', 'iva': 'tax', 'rabatt': 'discount', 'remise': 'discount', 'descuento': 'discount', 'sconto': 'discount',
  'datum': 'date',
  'fecha': 'date',
  'tổng cộng': 'total',
  'tổng tiền': 'total',
  'thành tiền': 'total',
  'tiền mặt': 'cash',
  'tiền thừa': 'change', 'trả lại': 'change', 'thuế': 'tax',
};

/// Longer words first, as some contain others.
RegExp _anyOf(Iterable<String> words) =>
    RegExp(([...words]..sort((a, b) => b.length.compareTo(a.length))).map(RegExp.escape).join('|'));

final _insidePattern = _anyOf(_wordsInside.keys);
final _alonePattern = RegExp(
  '(?<![\\p{L}\\p{M}])(?:${_anyOf(_wordsAlone.keys).pattern})(?![\\p{L}\\p{M}])',
  unicode: true,
);

/// [line] in lower case with the labels it has in other languages in English.
String _inEnglish(String line) {
  // Faded print reads as "T0TAL" or "T8TAL".
  final lower = line.toLowerCase().replaceAll(RegExp('(?<=[a-z])[08](?=[a-z])'), 'o');
  // "Bar" is cash on a German bill and a place to drink elsewhere.
  return lower
      .replaceAllMapped(_insidePattern, (m) => ' ${_wordsInside[m[0]]} ')
      .replaceAllMapped(
        _alonePattern,
        (m) => m[0] == 'bar' && !RegExp(r'^bar\W').hasMatch(lower) ? 'bar' : _wordsAlone[m[0]]!,
      )
      .trim();
}

/// The currency a receipt is in when it names none: only some languages and
/// ways to write money give it away.
String? _currencyOfLanguage(String text) {
  if (RegExp(r'\d\s?円|[\u3040-\u30FF]').hasMatch(text)) return 'JPY';
  if (RegExp(r'\d\s?원|[\uAC00-\uD7AF]{2}').hasMatch(text)) return 'KRW';
  if (RegExp(r'\d\s?元|人民币|微信支付|支付宝').hasMatch(text)) return 'CNY';
  if (RegExp(r'\d\s?[đ₫]').hasMatch(text)) return 'VND';
  if (RegExp(r'[\u0900-\u097F]{2}').hasMatch(text)) return 'INR';
  if (RegExp(r'[\u0E00-\u0E7F]{2}').hasMatch(text)) return 'THB';
  // Malaysia has the same words, with sen.
  if (_thousandsOnly(text) &&
      RegExp(
        r'\b(?:tunai|kembali(?:an)?|ppn|pb ?1|pajak|kasir|npwp|harga|jl|jakarta|indonesia|struk|diskon|bayar|belanja|rupiah)\b',
      ).hasMatch(text.toLowerCase())) {
    return 'IDR';
  }
  return null;
}

/// Whether the prices are like 25.000 or 25,000, as in Indonesia, and none has
/// decimals.
bool _thousandsOnly(String text) {
  final thousands = RegExp(r'(?<![\d.,])\d{1,3}(?:[.,]\d{3})+(?![\d.,])').allMatches(text).length;
  final cents = RegExp(r'(?<![\d.,])\d+[.,]\d{2}(?![\d.,%])').allMatches(text).length;
  return thousands > 1 && thousands > cents * 2;
}

/// Where the user's own money has decimals, such prices are likely rupiah.
bool _rupiahLikely(String text, String fallback) => _shownDecimals(fallback) > 0 && _thousandsOnly(text);

/// How many decimals receipts show in [currency]. Rupiah have sen on paper
/// only, so 25.000 is twenty-five thousand.
int _shownDecimals(String currency) =>
    const {'IDR', 'HUF', 'COP', 'LAK', 'MMK', 'KHR', 'UZS', 'TZS', 'LBP'}.contains(currency)
    ? 0
    : currencyOf(currency).decimals;

/// The number in [raw]. Where money shows no [decimals], points and commas are
/// for thousands, except before a last ",00".
double? _number(String raw, int decimals) {
  final s = raw.replaceAll(' ', '');
  if (decimals > 0) return parseDecimal(s);
  final m = RegExp(r'^(-?[\d.,]*?\d{3})[.,](\d{2})$').firstMatch(s);
  return double.tryParse('${(m?[1] ?? s).replaceAll(RegExp(r'[.,]'), '')}${m == null ? '' : '.${m[2]}'}');
}
