import 'package:material_ui/material_ui.dart';

/// Icons the user can pick for categories, accounts, goals and groups.
/// They are stored by name so saved data survives icon font changes.
const Map<String, IconData> appIcons = {
  // Food & drink
  'restaurant': Icons.restaurant_rounded,
  'fastfood': Icons.fastfood_rounded,
  'cafe': Icons.local_cafe_rounded,
  'bar': Icons.local_bar_rounded,
  'grocery': Icons.local_grocery_store_rounded,
  'bakery': Icons.bakery_dining_rounded,
  'icecream': Icons.icecream_rounded,
  'pizza': Icons.local_pizza_rounded,
  'delivery': Icons.delivery_dining_rounded,
  // Shopping
  'shopping': Icons.shopping_bag_rounded,
  'cart': Icons.shopping_cart_rounded,
  'clothes': Icons.checkroom_rounded,
  'gift': Icons.card_giftcard_rounded,
  'devices': Icons.devices_rounded,
  'phone': Icons.smartphone_rounded,
  'watch': Icons.watch_rounded,
  'diamond': Icons.diamond_rounded,
  'store': Icons.storefront_rounded,
  // Transport
  'car': Icons.directions_car_rounded,
  'fuel': Icons.local_gas_station_rounded,
  'bus': Icons.directions_bus_rounded,
  'train': Icons.train_rounded,
  'taxi': Icons.local_taxi_rounded,
  'flight': Icons.flight_rounded,
  'bike': Icons.pedal_bike_rounded,
  'parking': Icons.local_parking_rounded,
  'boat': Icons.directions_boat_rounded,
  'ev': Icons.ev_station_rounded,
  'repair': Icons.car_repair_rounded,
  'tire': Icons.tire_repair_rounded,
  'carwash': Icons.local_car_wash_rounded,
  'windscreen': Icons.airport_shuttle_rounded,
  'battery': Icons.battery_charging_full_rounded,
  // Home
  'home': Icons.home_rounded,
  'rent': Icons.apartment_rounded,
  'bolt': Icons.bolt_rounded,
  'water': Icons.water_drop_rounded,
  'wifi': Icons.wifi_rounded,
  'tv': Icons.tv_rounded,
  'furniture': Icons.chair_rounded,
  'tools': Icons.handyman_rounded,
  'cleaning': Icons.cleaning_services_rounded,
  'laundry': Icons.local_laundry_service_rounded,
  'garden': Icons.yard_rounded,
  // Health & care
  'health': Icons.favorite_rounded,
  'medical': Icons.medical_services_rounded,
  'pharmacy': Icons.medication_rounded,
  'fitness': Icons.fitness_center_rounded,
  'spa': Icons.spa_rounded,
  'haircut': Icons.content_cut_rounded,
  'soap': Icons.soap_rounded,
  'dentist': Icons.mood_rounded,
  // Fun
  'movie': Icons.movie_rounded,
  'music': Icons.music_note_rounded,
  'game': Icons.sports_esports_rounded,
  'sports': Icons.sports_soccer_rounded,
  'party': Icons.celebration_rounded,
  'travel': Icons.luggage_rounded,
  'hotel': Icons.hotel_rounded,
  'beach': Icons.beach_access_rounded,
  'camera': Icons.photo_camera_rounded,
  'book': Icons.menu_book_rounded,
  'ticket': Icons.confirmation_number_rounded,
  'subscriptions': Icons.subscriptions_rounded,
  // Family & life
  'child': Icons.child_care_rounded,
  'pet': Icons.pets_rounded,
  'school': Icons.school_rounded,
  'family': Icons.family_restroom_rounded,
  'charity': Icons.volunteer_activism_rounded,
  'couple': Icons.favorite_border_rounded,
  'group': Icons.groups_rounded,
  'person': Icons.person_rounded,
  // Money
  'salary': Icons.payments_rounded,
  'wallet': Icons.account_balance_wallet_rounded,
  'bank': Icons.account_balance_rounded,
  'card': Icons.credit_card_rounded,
  'savings': Icons.savings_rounded,
  'invest': Icons.trending_up_rounded,
  'cash': Icons.money_rounded,
  'coins': Icons.paid_rounded,
  'tax': Icons.receipt_long_rounded,
  'insurance': Icons.shield_rounded,
  'loan': Icons.request_quote_rounded,
  'fees': Icons.percent_rounded,
  'refund': Icons.replay_rounded,
  'business': Icons.business_center_rounded,
  'freelance': Icons.laptop_mac_rounded,
  'interest': Icons.show_chart_rounded,
  'crypto': Icons.currency_bitcoin_rounded,
  'exchange': Icons.currency_exchange_rounded,
  'handshake': Icons.handshake_rounded,
  'transfer': Icons.swap_horiz_rounded,
  // Misc
  'work': Icons.work_rounded,
  'star': Icons.star_rounded,
  'flag': Icons.flag_rounded,
  'bills': Icons.receipt_rounded,
  'mail': Icons.mail_rounded,
  'cloud': Icons.cloud_rounded,
  'ai': Icons.auto_awesome_rounded,
  'build': Icons.build_rounded,
  'key': Icons.key_rounded,
  'smoking': Icons.smoking_rooms_rounded,
  'other': Icons.category_rounded,
  'more': Icons.more_horiz_rounded,
};

IconData iconFor(String? key) => appIcons[key] ?? Icons.category_rounded;

/// Colors the user can pick for categories, accounts and friends.
const List<Color> appPalette = [
  Color(0xFFEF4444),
  Color(0xFFF97316),
  Color(0xFFF59E0B),
  Color(0xFFEAB308),
  Color(0xFF84CC16),
  Color(0xFF22C55E),
  Color(0xFF10B981),
  Color(0xFF14B8A6),
  Color(0xFF06B6D4),
  Color(0xFF0EA5E9),
  Color(0xFF3B82F6),
  Color(0xFF6366F1),
  Color(0xFF8B5CF6),
  Color(0xFFA855F7),
  Color(0xFFD946EF),
  Color(0xFFEC4899),
  Color(0xFFF43F5E),
  Color(0xFF78716C),
  Color(0xFF64748B),
  Color(0xFF0F766E),
];

/// Accent colors offered for the app.
const Map<String, Color> themeSeeds = {
  'Marigold': Color(0xFFFFC533),
  'Iris': Color(0xFF5B5BD6),
  'Emerald': Color(0xFF0E9F6E),
  'Ocean': Color(0xFF0B74DE),
  'Sunset': Color(0xFFE8590C),
  'Rose': Color(0xFFD6336C),
  'Grape': Color(0xFF8E44CE),
  'Teal': Color(0xFF0C8599),
};

/// A stable color for a name, used for friend avatars.
Color colorForName(String name) {
  var h = 0;
  for (final c in name.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return appPalette[h % appPalette.length];
}
