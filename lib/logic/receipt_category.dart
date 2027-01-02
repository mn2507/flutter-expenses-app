part of 'receipt_parser.dart';

// What a receipt is for. One word is a poor guide: a petrol station takes
// "smart" cards, a supermarket sells tea and a café is in the "market" street.
// So every clue on the receipt counts, by how much it gives away, and the
// category with the most wins.

/// The clues for the built-in category [id]. In all of them, `*` stands for
/// any letters.
class _Clues {
  const _Clues(this.id, {this.shops = '', this.proof = '', this.goods = ''});

  final String id;

  /// What such a shop has in its name, and the names of well-known ones.
  final String shops;

  /// What hardly any other receipt says.
  final String proof;

  /// What is sold there, which others can sell as well.
  final String goods;
}

const _clues = [
  _Clues(
    'cat_transport_fuel',
    shops:
        'petronas, shell, petron, caltex, bhpetrol, bhp petrol, bhp, esso, exxon*, mobil, chevron, texaco, pertamina, '
        'spbu, bharat petroleum, indian oil, hindustan petroleum, sinopec, petrochina, eneos, idemitsu, totalenergies, '
        'aral, repsol, petrol station, stesen minyak, gas station, filling station, service station, petroleum, petrol, '
        '加油站, ガソリン, 주유소',
    proof:
        r'petrol, diesel*, gasoline, unleaded, ron ?9\d, budi ?95, budi madani, primax*, v[- ]?power, fuel ?save, '
        r'synergy, mogas, euro ?5, bbm, pertamax, pertalite, solar, pump ?(?:no|number|id|#)?\.?:? ?\d+, nozzle, '
        r'fuel*, per lit(?:re|er), (?:rm|\$|€|£) ?/ ?(?:l|lit(?:re|er)), \d+[.,]\d+ ?(?:lit(?:re|er)s?|ltrs?|lit|l)'
        r'(?: ?[@x*]| at), ガソリン, レギュラー, ハイオク, 휘발유, 경유, 汽油, 柴油',
  ),
  _Clues(
    'cat_transport_parking',
    shops:
        'parking, parkir, car ?park, tempat letak kereta, letak kereta, metro parking, secure parking, wilson parking, '
        'touch ?n ?go sdn, plus malaysia, plus expressways*, litrak, lebuhraya, expressway, 駐車場, 停车场, 주차장',
    proof: r'parking, parkir, toll, entry time, exit time, time in, time out, duration, plaza tol, ticket lost, parked',
  ),
  _Clues(
    'cat_transport_taxi',
    shops: 'grab, grabcar, uber, lyft, gojek, bolt, airasia ride, taxi, teksi, indrive, maxim, タクシー, 택시, 出租车, 滴滴',
    proof: r'ride, trip fare, pick[- ]?up point, drop[- ]?off, booking fee, your trip, taxi fare, ride fare',
  ),
  _Clues(
    'cat_transport_public',
    shops:
        'rapid ?kl, rapid rail, rapid penang, mrt, lrt, ktm*, keretapi tanah melayu, erl, klia ekspres, metro rail, '
        'railway*, smrt, sbs transit, transitlink, ets, bas ekspres, easybook, busonlineticket, transnasional, 地铁, 鉄道',
    proof: r'boarding station, train ticket, bus ticket, single journey, platform no, coach no, monorail',
  ),
  _Clues(
    'cat_vehicle_tires',
    shops: 'tyres?, tires?, tayar, ban mobil',
    proof: r'tyres?, tires?, tayar, wheel alignment, wheel balancing, balancing, alignment, \d{3}/\d{2} ?z?r ?\d{2}',
  ),
  _Clues(
    'cat_vehicle_wash',
    shops: 'car ?wash, cuci kereta, auto detailing',
    proof: 'car ?wash, cuci kereta, snow wash',
  ),
  _Clues('cat_vehicle_windscreen', shops: 'windscreen*, cermin kereta', proof: 'windscreen, windshield'),
  _Clues(
    'cat_vehicle_service',
    shops:
        'workshop, bengkel, auto service, car service, perodua service, proton service, service cent(?:re|er), '
        'auto ?parts?, motor parts?, spare parts?, alat ganti, motorsports?, car accessor*',
    proof:
        'engine oil, oil filter, air filter, brake pads?, brake fluid, spark plugs?, gearbox, gear oil, radiator, coolant, '
        'mileage, minyak hitam, lubricants?, 10w-?40, 5w-?30, 15w-?40, 5w-?40, suspension, absorber, timing belt, mechanic',
    goods: 'motor, auto, vehicle, labour',
  ),
  _Clues(
    'cat_vehicle_roadtax',
    proof: 'road ?tax, cukai jalan, lesen kenderaan motor, puspakom',
    shops: 'jpj, puspakom',
  ),
  _Clues(
    'cat_food_coffee',
    shops:
        'starbucks, coffee bean, zus, zus coffee, gigi coffee, tealive, chagee, gong ?cha, chatime, koi the, koi, oldtown, '
        'old town white coffee, costa coffee, dunkin*, luckin, kenangan, big apple donuts, j\\.?co, tim hortons, '
        'baskin robbins, inside scoop, llaollao, caf[eé]s?, coffee, kopi, tea ?house, bubble tea, boba, dessert*, '
        'gelato, ice cream, patisserie, 奶茶, 咖啡, カフェ, 카페, 커피, 스타벅스',
    proof: 'latte, cappuccino, americano, espresso, mocha, macchiato, frappuccino, flat white, cold brew, milk tea, thai tea, iced tea, 拿铁, 아메리카노, カフェラテ',
    goods: 'coffee, kopi, cakes?, croissant, muffin, do(?:nut|nat)s?, waffle, tart, puff, cookies?, iced, ice cream, scoop, jelly',
  ),
  _Clues(
    'cat_food_delivery',
    shops: 'grabfood, foodpanda, shopeefood, deliveroo, doordash, ubereats, uber eats, gofood, grubhub, 美团, 饿了么, 배달의민족',
    proof: 'delivery fee, your rider, food delivery',
  ),
  _Clues(
    'cat_food_bars',
    shops: 'pub, wine bar, sports bar, brewery, taproom, bar ?& ?grill, bistro ?& ?bar, lounge, 居酒屋',
    proof: 'draught, happy hour, half pint, full pint, pint, cocktails?, whisk(?:e)?y, tequila, vodka',
    goods: 'beer, wine, tiger, heineken, carlsberg, guinness',
  ),
  _Clues(
    'cat_food_restaurants',
    shops:
        'restaurants?, restoran, ristorante, trattoria, pizz*, burgers?, kitchen, bistro, grill*, sushi, kopitiam, '
        'mamak, mcdonalds?, mcd, mcdonald, kfc, subway, dominos?, domino, diner, eatery, noodles?, ramen, steak*, '
        'food court, foods?, food ?corner, warung, warong, nasi, mee, satay, nando*, texas chicken, marrybrown, secret recipe, '
        'pappa ?rich, sushi king, sakae, burger king, wendys?, taco bell, popeyes, chili*, tgi, pizza hut, kenny rogers, '
        'the chicken rice shop, chicken rice, seafood, makanan laut, bbq, steamboat, hot ?pot, haidilao, dim sum, dimsum, '
        'selera, catering, rumah makan, bakso, ayam, masakan, medan selera, tandoor*, curry house, banana leaf, '
        'f&b, f ?& ?b, cuisine, canteen, kantin, brasserie, '
        '餐厅, 餐廳, 饭店, 餐饮, 火锅, 火鍋, 食堂, 酒楼, レストラン, ラーメン, 寿司, 식당, 치킨',
    proof:
        r'dine[- ]?in, take ?away, table ?(?:no|number|#)?\.?:? ?\w{1,3}\d, guests?, waiter, waitress, pb ?1, pajak resto*, '
        r'makan, bungkus, set lunch, set meal, set dinner, value meal, main course, appeti[sz]ers?, 桌号, 桌號, テーブル',
    goods:
        'nasi, mee, mihun, bihun, kuey teow, roti canai, naan, ayam goreng, goreng, satay, rendang, tom ?yam, laksa, soup, '
        'noodles?, fried rice, chicken chop, burger, pizza, pasta, spaghetti, steak, fries, salad, sandwich, '
        'teh tarik, teh o, teh ais, milo ais, limau ais, ice lemon tea, ikan bakar, curry, kari, dim sum, tofu, grilled, '
        'sashimi, ramen, sushi, udon, dumplings?, sambal, kailan, kangkung, fried, steamed, lunch, dinner, breakfast, vege, meats?, chicken, beef, pork, prawns?, rice, bowl, baso, bakso, bubur, pax, cheeseburger, mcchicken, nuggets, 米饭, 炒饭',
  ),
  _Clues(
    'cat_groceries_bakery',
    shops: 'baker(?:y|ies|s), bakehouse, boulangerie, confectionery, cake ?house, pastry, breadtalk, lavender, roti ?boy, tous les jours, パン, 베이커리, 面包',
    goods: 'bread, buns?, croissant, loaf, pastry, danish, roti, toast, eclairs?, tarts?, cakes?',
  ),
  _Clues(
    'cat_groceries',
    shops:
        'supermarkets?, super market, hypermarkets?, hyper ?market, grocer*, mini ?markets?, pasar ?raya, pasar ?mini, mart, '
        'mini ?mart, market, pasar, tesco, walmart, aeon, giant, lotus*, costco, aldi, lidl, carrefour, kroger, whole foods, '
        'trader joe*, safeway, sainsbury*, coles, woolworths, 7[- ]?eleven, familymart, family mart, fairprice, '
        'jaya grocer, mydin, village grocer, ben\'?s independent, nsk, econsave, hero market, tf value, kk super*, 99 ?speed ?mart, '
        'speedmart, 99 speed, cold storage, sheng siong, emart24, mynews, cu mart, bataras, servay, the store, billion, maslee, '
        'indomaret, alfamart, hypermart, swalayan, toserba, kedai runcit, pasaraya, fresh ?mart, provision*, butcher*, '
        'sundry, convenience, cash ?(?:&|and) ?carry, 超市, 便利店, スーパー, コンビニ, セブン-?イレブン, ファミリーマート, ローソン, 마트, 편의점',
    goods:
        'milk, susu, eggs?, telur, beras, sugar, gula, flour, tepung, cooking oil, onions?, bawang, potato(?:es)?, garlic, '
        'tomato(?:es)?, carrots?, apples?, bananas?, oranges?, vegetables?, sayur, fruits?, biscuits?, detergent, tissue, '
        'yogh?urt, cheese, butter, cereal, maggi, instant noodles?, sardines?, ikan, sawi, chilli, grapes?, mineral water, '
        'gardenia, dutch lady, nestle, farm fresh, barcode, 100plus, diapers?, toilet roll, dishwash*, 牛乳, 牛奶, 鸡蛋',
  ),
  _Clues(
    'cat_health_pharmacy',
    shops:
        'pharmac*, farmasi, guardian, watsons?, caring, alpro, big pharmacy, aa pharmacy, cvs, walgreens, boots, drug ?stores?, '
        'apotek, apotik, 药房, 药店, 藥房, 薬局, ドラッグストア, 약국',
    proof:
        'panadol, paracetamol, ibuprofen, tablets?, capsules?, antibiotics?, cough syrup, ubat, pharmacist, aspirin, '
        'antihistamine, prescription',
    goods: 'vitamins?, supplements?, plaster, mask, tabs?, caps, ointment',
  ),
  _Clues(
    'cat_health_doctor',
    shops:
        'clinic, klinik, hospital, medical cent(?:re|er), dental, dentist, pergigian, poliklinik, polyclinic, optical, '
        'optometrist, physio*, surgery, 병원, 诊所, 医院, クリニック, 病院',
    proof: 'consultation*, doctor, patient*, pesakit, doktor, diagnosis, medication, x-?ray, scaling, treatment',
  ),
  _Clues(
    'cat_health_fitness',
    shops: 'fitness, gym, anytime fitness, celebrity fitness, chi fitness, yoga, pilates, crossfit',
    proof: 'gym membership, personal training, yoga class',
  ),
  _Clues(
    'cat_personal_hair',
    shops: 'barber*, hair ?saloon, hair ?salon, hair, saloon, salon, hairdress*, gunting rambut, 美发, 美容室, 미용실',
    proof: 'haircut, hair cut, hair colou?r*, rebonding, shampoo & blow, wash & blow, perm',
  ),
  _Clues(
    'cat_personal_spa',
    shops: 'spa, massage, reflexology, urut, マッサージ, 按摩',
    proof: 'massage, foot reflexology, facial, body scrub',
  ),
  _Clues(
    'cat_personal_skincare',
    shops: 'sephora, innisfree, the body shop, l\'?occitane, sasa, kiehl*, tonymoly, beauty, cosmetics?, etude house, laneige',
    proof: 'lipstick, mascara, foundation, moisturi[sz]er, serum, sunscreen, cleanser, toner',
  ),
  _Clues(
    'cat_shopping_clothes',
    shops:
        'uniqlo, h&m, h ?& ?m, zara, padini, cotton on, brands outlet, levis?, nike, adidas, puma, bata, skechers, mango, '
        'fashion, apparel, boutique, clothing, garments?, textiles?, tailor*, butik, pakaian, shoes?, footwear, kasut, f\\.?o\\.?s, '
        'ユニクロ',
    proof: 'shirts?, t-?shirts?, jeans, trousers, blouse, skirt, socks, sneakers, baju, seluar, kasut, tudung, shoes?',
  ),
  _Clues(
    'cat_shopping_electronics',
    shops:
        'senheng, senq, harvey norman, best denki, switch, machines, apple store, samsung, huawei, xiaomi, best buy, courts, '
        'electronics?, electrical*, elektrik, computers?, computer, all it, thunder match, tmt, challenger, yodobashi, '
        'ビックカメラ, ヨドバシ',
    proof:
        'usb*, hdmi, charger, laptop, keyboard, ssd, power ?bank, earphones?, headphones?, printer, adapter, monitor',
  ),
  _Clues(
    'cat_shopping_gifts',
    shops: 'gifts?, souvenirs?, florist, flowers?, hadiah, toko bunga, kedai bunga',
    proof: 'bouquet, gift wrap*, souvenir',
  ),
  _Clues(
    'cat_shopping',
    shops:
        'ikea, amazon, shopee, lazada, taobao, tiktok shop, shein, aliexpress, department store, decathlon, daiso, miniso, '
        'mr\\.? ?d\\.?i\\.?y\\.?, mr diy, d\\.i\\.y, eco[- ]?shop, parkson, isetan, sogo, metrojaya, target, kaison, nitori, '
        'muji, gift ?& ?deco, enterprise store, trading store, ダイソー, 다이소, 百货, 百均',
    proof: 'estimated delivery, seller, shipping fee, order placed',
    goods: 'decoration, household, hook, tape, basket, cable',
  ),
  _Clues(
    'cat_education_books',
    shops:
        'book ?stores?, book ?shop, bookstores?, books?, book ?cent(?:re|er), popular book, mph, kinokuniya, times bookstores, stationer*, '
        'stationery, alat tulis, kedai buku, 书店, 書店, 서점',
    proof: 'novel, paperback, textbook, exercise book, isbn, buku, photocop(?:y|ies), laminate',
    goods: 'pen, pencil, stationery, paper, file',
  ),
  _Clues(
    'cat_education_tuition',
    shops: 'tuition, tuisyen, university, universiti, college, kolej, academy, akademi, kumon',
    proof: 'tuition fees?, yuran, semester, course fee, enrol?lment, registration fee, school fees?',
  ),
  _Clues(
    'cat_home_maintenance',
    shops:
        'hardware, perkakasan, plumb*, home ?pro, ace hardware, building materials?, paint, timber, aircond*, renovation, '
        'besi, construction materials?, home depot, lowe\'?s, 五金',
    proof:
        'cement, simen, plywood, screws?, screwdriver, drill, hammer, pvc pipe, pipe, sand ?paper, paint, nippon paint, wall plug, '
        'bolts?, hinge, pasir, besi, batu [13]/[24], silicone, sealant, welding, steel, bricks?, valve, padlock, bulb',
    goods: 'hose, wire, glue, brush, nails?, wood, elbow, socket, roller',
  ),
  _Clues(
    'cat_home_utilities',
    shops:
        'tenaga nasional, tnb, air selangor, syabas, saj, pba, sesb, sarawak energy, indah water, iwk, gas petronas, sp group, '
        'pln, pdam, water bill, electricity, electric bill',
    proof: 'kwh, meter reading, electricity, bekalan elektrik, tariff, tarif, billing period, tempoh bil, bil elektrik, bil air',
  ),
  _Clues(
    'cat_bills_phone',
    shops:
        'maxis, celcom*, celcomdigi, digi, hotlink, u mobile, tune talk, yoodo, xox, singtel, starhub, telkomsel, '
        'vodafone, t-mobile, verizon, at&t',
    proof: 'postpaid, prepaid, mobile plan, roaming, sim card, prepaid reload, data plan',
  ),
  _Clues(
    'cat_home_internet',
    shops: 'unifi, telekom malaysia, time dotcom, time internet, astro fibre, indihome, allo, broadband',
    proof: 'broadband, fibre, internet bill, mbps, streamyx',
  ),
  _Clues(
    'cat_bills_ai',
    shops:
        'openai, chatgpt, anthropic, claude, claude\\.ai, midjourney, perplexity, cursor, github copilot, elevenlabs',
    proof: 'chatgpt plus, claude pro, claude max, gemini advanced, google ai pro, copilot pro',
  ),
  _Clues(
    'cat_bills_streaming',
    shops: 'netflix, spotify, youtube, youtube premium, disney\\+?, disney plus, hbo, viu, iqiyi, apple music, prime video, astro, joox',
    proof: 'premium individual, premium family, streaming plan',
  ),
  _Clues(
    'cat_bills_software',
    shops:
        'icloud*, google one, microsoft, adobe, dropbox, notion, canva, github, app store, google play, apple\\.com/bill, godaddy, '
        'namecheap, cloudflare',
    proof: 'monthly subscription, annual plan, subscription, renews on, microsoft 365, office 365, creative cloud, domain name',
  ),
  _Clues(
    'cat_entertainment_movies',
    shops:
        'cinemas?, cinema, gsc, golden screen, tgv, mbo, mmcineplexes, cathay cineplex*, cineplex*, amc, lfs, dadi, cinepolis, xxi, '
        '映画館, 电影院, 영화관',
    proof: r'hall ?\d+, screen ?\d+, popcorn, movie, show ?time, seats? ?(?:no)?\.?:? ?[a-k]\d+',
  ),
  _Clues(
    'cat_entertainment_games',
    shops: 'steam, steamgames*, playstation, nintendo, xbox, razer gold, garena, codashop, arcade, timezone, molly fantasy, gaming',
    proof: 'in-game, game card, tokens?, diamonds',
  ),
  _Clues(
    'cat_entertainment_sports',
    shops: 'badminton, futsal, bowling, golf, sports? cent(?:re|er), swimming pool, stadium, pickleball, tennis',
    proof: 'court rental, court booking, court ?\\d+, lane ?\\d+, shuttlecock, green fee',
  ),
  _Clues(
    'cat_entertainment',
    shops: 'karaoke, museum, muzium, theme park, redbox, zoo, aquaria, sunway lagoon, legoland, theat(?:re|er), escape room, カラオケ',
    proof: 'admission, admit one, entrance fee, adult ticket, child ticket',
  ),
  _Clues(
    'cat_travel_flights',
    shops:
        'airasia, malaysia airlines, batik air, firefly, scoot, singapore airlines, emirates, airlines?, airways, garuda, lion air, '
        'cathay pacific, ryanair, easyjet, 航空',
    proof: 'boarding pass, flight*, itinerary, departure, baggage, airport tax, e-?ticket, pnr',
  ),
  _Clues(
    'cat_travel_hotels',
    shops:
        'hotel, hotels, resort*, homestay, hostel, agoda, booking\\.com, airbnb, marriott, hilton, motel, guest ?house, villa, inn, '
        '酒店, ホテル, 旅館, 호텔',
    proof: 'check[- ]?in, check[- ]?out, room ?(?:no|rate|charge), nights?, tourism tax, deluxe room, room type, reservation',
  ),
  _Clues(
    'cat_travel_car',
    shops: 'car rental, kereta sewa, hertz, avis, socar, gocar',
    proof: 'rental days?, car rental, sewa kereta',
  ),
  _Clues(
    'cat_pets_vet',
    shops: 'veterinar*, vet, animal hospital, animal clinic, klinik haiwan, 动物医院, 動物病院',
    proof: 'deworm*, spay, neuter, rabies',
  ),
  _Clues(
    'cat_pets_food',
    shops: 'pet ?shop, pet ?store, pets?, pet ?world, pet lovers*, petsmart, petco, kedai haiwan, ペットショップ, 宠物',
    proof: 'cat food, dog food, cat litter, royal canin, whiskas, pedigree, friskies, kibble, aquarium',
  ),
  _Clues(
    'cat_family_toys',
    shops: 'toys?, toys ?r ?us, toys"?r"?us, lego, hamleys, mainan, トイザらス',
    proof: 'lego, doll, puzzle, toys?, action figure',
  ),
  _Clues(
    'cat_family_childcare',
    shops: 'nursery, taska, tadika, kindergarten, kindy, day ?care, childcare, mothercare, baby',
    proof: 'childcare fees?, diapers?, pampers, infant formula, baby wipes',
  ),
  _Clues(
    'cat_insurance_car',
    proof: 'motor insurance, car insurance, insurans kenderaan, comprehensive cover, no claim discount, ncd, windscreen cover',
  ),
  _Clues(
    'cat_insurance',
    shops: 'insurance, insurans, takaful, prudential, aia, great eastern, allianz, etiqa, zurich, manulife, tokio marine, axa, 保险, 保険',
    proof: 'premium due, policy no*, policy number, sum insured, sum assured, no polisi',
  ),
  _Clues(
    'cat_taxes_fines',
    proof: 'saman, kompaun, summons, compound notice, traffic fine, parking fine, penalty notice, offence',
  ),
  _Clues(
    'cat_taxes_income',
    shops: 'lhdn, lembaga hasil dalam negeri, hasil, irs, hmrc',
    proof: 'income tax, cukai pendapatan, tax assessment, pcb',
  ),
  _Clues(
    'cat_donations',
    shops:
        'masjid, surau, church, gereja, temple, kuil, charity, unicef, mercy malaysia, red crescent, red cross, tabung, '
        'foundation, yayasan, pertubuhan kebajikan',
    proof: 'donation, derma, sumbangan, infaq, sedekah, zakat, tithe, offering',
  ),
  _Clues(
    'cat_home',
    shops: 'laundry, dobi, laundromat, dry ?clean*, self service laundry, furniture, perabot, sofa, mattress, lighting',
    proof: 'washer, dryer, wash & fold, dry cleaning, mattress, wardrobe, sofa, curtains?',
  ),
];

/// Any of the [words] in text in lower case. Recognition loses spaces, so long
/// words also count inside others; short ones have to stand alone.
RegExp? _clue(String words) {
  if (words.isEmpty) return null;
  final parts = [
    for (final word in words.split(', '))
      () {
        final w = word.replaceAll(RegExp(r'(?<=[\p{L}])\*', unicode: true), r'\w*');
        final letters = word.replaceAll(RegExp(r'\(.*?\)|[^\p{L}]', unicode: true), '').length;
        if (RegExp('[\u3000-\u9FFF\uAC00-\uD7AF]').hasMatch(word)) return w;
        return '${letters < 8 || word.contains(r'\') ? '(?<![a-z])' : ''}$w${letters < 8 && !word.endsWith('*') ? '(?![a-z])' : ''}';
      }(),
  ];
  return RegExp(parts.join('|'));
}

final _patterns = [
  for (final c in _clues) (id: c.id, shops: _clue(c.shops), proof: _clue(c.proof), goods: _clue(c.goods)),
];

/// Lines about where a shop is or how it was paid. "Jalan Pasar" is no market,
/// and GrabPay pays for anything.
final _asideLine = RegExp(
  r'\b(?:jalan|jln|lorong|lrg|taman|tmn|street|road|avenue|persiaran|lebuh|kampung|kg|bandar|kawasan|level|floor|tingkat|menara'
  r'|wisma|plaza|e-?mail|www|https?|tel|fax|visa|master(?:card)?|debit|credit|e-?wallet|grab ?pay|shopee ?pay|touch ?n ?go|tng'
  r'|boost|duitnow|qr ?pay|apple ?pay|google ?pay|samsung ?pay|points?|member(?:ship)?|loyalty|bonus ?link|download|app|follow'
  r'|facebook|instagram|wifi|password)\b|\b\d{5}\b|@',
);

/// The id of the built-in category that something [said], such as "60 at Shell",
/// is about, and whether that is clear.
(String?, bool) spokenCategory(String said) => _categoryOf(said);

/// The id of the built-in category that [lines], in lower case, are about, and
/// whether that is clear. [name] is who was paid. Null when nothing gives it
/// away.
(String?, bool) _categoryOf(String? name, [List<String> lines = const []]) {
  final shop = name?.toLowerCase() ?? '';
  final useful = [
    for (final l in lines)
      if (!_asideLine.hasMatch(l)) l,
  ];
  // The name can take two lines, and what kind of shop it is can be in the second.
  final top = useful.take(4).join('\n');
  final body = useful.join('\n');
  final all = '$shop\n$body';
  int different(RegExp? clue, String text) => clue == null ? 0 : {for (final m in clue.allMatches(text)) m[0]}.length;
  final scores = <String, int>{};
  for (final c in _patterns) {
    final named = different(c.shops, shop) > 0
        ? 6
        : different(c.shops, top) > 0
        ? 4
        : math.min<int>(different(c.shops, body), 1);
    final int score = named + math.min<int>(different(c.proof, all), 3) * 3 + math.min<int>(different(c.goods, all), 5);
    if (score > 0) scores[c.id] = score;
  }
  // Without a word about fuel, it was something from the shop at the station.
  final station = _patterns.first;
  if (different(station.proof, all) == 0 &&
      scores.keys.any((id) => id.startsWith('cat_food') || id.startsWith('cat_groceries'))) {
    scores.remove(station.id);
  }
  if (scores.isEmpty) return (null, false);

  // Coffee and a meal are both food, and together outweigh a loaf of bread.
  String family(String id) => id.split('_').take(2).join('_');
  final families = <String, int>{};
  for (final e in scores.entries) {
    families.update(family(e.key), (v) => v + e.value, ifAbsent: () => e.value);
  }
  final ranked = [...families.keys]..sort((a, b) => families[b]!.compareTo(families[a]!));
  final most = families[ranked.first]!;
  final next = ranked.length > 1 ? families[ranked[1]]! : 0;
  // A single word about something others sell too is no more than a hunch.
  if (most == next && most < 2) return (null, false);
  final inside = [
    for (final c in _clues)
      if (scores.containsKey(c.id) && family(c.id) == ranked.first) c.id,
  ];
  return (inside.reduce((a, b) => scores[b]! > scores[a]! ? b : a), most >= 4 && most - next >= 2);
}
