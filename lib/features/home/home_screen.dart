import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/api.dart';
import '../../core/item_photo.dart';
import '../../core/nav.dart';
import '../../core/cart.dart';
import '../../core/media.dart';
import '../../core/models.dart';
import '../../core/place.dart';
import '../../core/site_chrome.dart';
import '../../core/cart_dock.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../shop/shop_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.seed});

  /// Fixed data instead of the network, for layout tests.
  @visibleForTesting
  final HomeData? seed;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  HomeData? _data;
  String? _error;
  bool _loading = true;
  String? _category;
  String _query = '';
  // The "Popular near you" tab: '' is All, otherwise a category key.
  String _popularTab = '';
  int _unread = 0;
  Timer? _debounce;
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.seed != null) {
      _data = widget.seed;
      _loading = false;
      return;
    }
    Place.instance.addListener(_load);
    homeSearch.addListener(_searchFromElsewhere);
    homeCategory.addListener(_categoryFromElsewhere);
    _load();
  }

  /// A category picked on another screen (the Categories page): show it here, as the website does.
  void _categoryFromElsewhere() {
    final k = homeCategory.value;
    if (k == null) return;
    homeCategory.value = null;
    _pick(k);
  }

  /// Choosing a category narrows Home to that category's shops; choosing it again, or "Clear", brings everything back.
  void _pick(String? key) {
    setState(() => _category = (key == null || key == _category) ? null : key);
    _load();
  }

  /// A search typed on another screen: show it in the box and run it.
  void _searchFromElsewhere() {
    final q = homeSearch.value;
    if (q.isEmpty) return;
    homeSearch.value = '';
    _searchController.text = q;
    _query = q;
    _load();
  }

  @override
  void dispose() {
    if (widget.seed == null) {
      Place.instance.removeListener(_load);
      homeSearch.removeListener(_searchFromElsewhere);
      homeCategory.removeListener(_categoryFromElsewhere);
    }
    _searchController.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final p = Place.instance;
      // Distances and "does not deliver" only mean something from where the customer really is. With the city default
      // the server is not given a position, so every shop is listed as orderable and nothing is wrongly crossed out.
      final d = await Api.home(lat: p.isCurrent ? p.lat : null, lng: p.isCurrent ? p.lng : null, category: _category, query: _query);
      if (!mounted) return;
      setState(() {
        _data = d;
        _loading = false;
      });
      // The bell's badge: unread notifications, when signed in. Best effort.
      if (Api.user != null) {
        Api.notifications()
            .then((n) {
              if (mounted) setState(() => _unread = n.unread);
            })
            .catchError((_) {});
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    }
  }

  /// Shops per category label, for the "12 shops" under each tile.
  /// The website's "Trending products": the top few of each category's row, most ordered first, no repeats, fourteen at most.
  List<TrendingItem> _trendingProducts(HomeData d) {
    final all = [for (final r in d.trending) ...r.items.take(4)]..sort((a, b) => b.orders.compareTo(a.orders));
    final seen = <String>{};
    return [
      for (final t in all)
        if (seen.add(t.id)) t,
    ].take(14).toList();
  }

  Category _focusedCategory(HomeData d) {
    final all = d.catalog.isNotEmpty ? d.catalog : d.categories;
    return all.firstWhere((c) => c.key == _category, orElse: () => Category(key: _category ?? '', label: 'Shops'));
  }

  bool _passes(Shop s) => true;

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final top = MediaQuery.of(context).padding.top;
    final shops = data == null ? <Shop>[] : data.shops.where(_passes).toList();
    // While typing a search the browsing sections step aside for the results.
    final searching = _query.trim().isNotEmpty;

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: _load,
        edgeOffset: top + 40,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            // ---- header: where to deliver, your profile, and the search -----------------------------------------------------
            AppHeader(
              unread: _unread,
              onAuthChanged: _load,
              controller: _searchController,
              onChanged: (v) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 400), () {
                  _query = v;
                  _load();
                });
              },
            ),

            // ---- promos -------------------------------------------------------------------------------------------
            if (data != null && data.promos.isNotEmpty && !searching)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
                  child: _PromoStrip(promos: data.promos),
                ),
              ),

            // ---- categories: one swipeable row of round photos -----------------------------------------------------------
            if (data != null && (data.catalog.isNotEmpty || data.categories.isNotEmpty) && !searching)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: 26),
                  child: _CategoryRail(categories: data.catalog.isNotEmpty ? data.catalog : data.categories, selected: _category, onPick: _pick),
                ),
              ),

            // ---- a chosen category: its shops, with "Clear" ------------------------------------------------------------------
            if (data != null && !searching && _category != null)
              SliverToBoxAdapter(child: _CategoryFocus(category: _focusedCategory(data), shops: shops, onClear: () => _pick(null))),

            // ---- order it again: only for someone who has ordered before (dish cards with a +) --------------------------
            if (data != null && !searching && _category == null && data.orderAgainItems.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 26, 16, 12),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text('Order it again', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: -0.3)),
                      ),
                      GestureDetector(
                        onTap: () => shellTab.value = tabOrders,
                        child: const Text(
                          'See all ›',
                          style: TextStyle(color: Hp.accentHi, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 176,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: data.orderAgainItems.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 12),
                    itemBuilder: (_, i) => _ReorderCard(item: data.orderAgainItems[i]),
                  ),
                ),
              ),
            ],

            // ---- popular near you: the shops, with an All / category filter, as the website's mobile home ------------
            if (data != null && !searching && _category == null && shops.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: _PopularStores(shops: shops, tab: _popularTab, onTab: (k) => setState(() => _popularTab = k)),
              ),
            ],

            // ---- search results ------------------------------------------------------------------------------------
            if (data != null && searching) ...[
              if (data.dishes.isNotEmpty) ...[
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(20, 22, 20, 10),
                    child: Text('Dishes and products', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
                  ),
                ),
                SliverList.builder(
                  itemCount: data.dishes.length,
                  itemBuilder: (_, i) => DishResultTile(item: data.dishes[i]),
                ),
              ],
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 22, 20, 10),
                  child: Text('Stores matching "$_query"', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
                ),
              ),
              if (shops.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Center(child: Text(data.dishes.isEmpty ? 'Nothing matches "$_query". Try another word.' : 'No stores with that name.', textAlign: TextAlign.center)),
                  ),
                )
              else
                SliverList.builder(
                  itemCount: shops.length,
                  itemBuilder: (_, i) => ShopCard(shop: shops[i]),
                ),
            ],

            // ---- trending products: one compact rail, as the website ------------------------------------------------------
            if (data != null && !searching && _category == null && _trendingProducts(data).isNotEmpty) SliverToBoxAdapter(child: _TrendingProducts(items: _trendingProducts(data))),
            if (!searching && _category == null) ...[
              if (_loading && data == null)
                SliverList.list(children: const [ShopSkeleton(), ShopSkeleton()])
              else if (_error != null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      children: [
                        Icon(Icons.wifi_off_rounded, size: 40, color: Hp.muted(context)),
                        const SizedBox(height: 10),
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 14),
                        FilledButton(onPressed: _load, child: const Text('Try again')),
                      ],
                    ),
                  ),
                )
              else if (data != null && shops.isNotEmpty) ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 36, 16, 14),
                    child: _SectionHead(title: 'All stores', subtitle: '${shops.length} ${shops.length == 1 ? 'store' : 'stores'} on Hyperpik'),
                  ),
                ),
                SliverList.builder(
                  itemCount: shops.length,
                  itemBuilder: (_, i) => Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
                    child: _StoreFeatureCard(shop: shops[i]),
                  ),
                ),
              ],
            ],
            const SliverToBoxAdapter(child: DockSpacer(base: 28)),
          ],
        ),
      ),
    );
  }
}

/// The categories as one swipeable row of round photos, the chosen one ringed in purple. Tapping it again clears it.
class _CategoryRail extends StatelessWidget {
  const _CategoryRail({required this.categories, this.selected, required this.onPick});
  final List<Category> categories;
  final String? selected;
  final ValueChanged<String?> onPick;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: _SectionHead(title: 'Shop by category'),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 112,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: categories.length,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (_, i) {
              final c = categories[i];
              return _CategoryBubble(category: c, on: selected == c.key, onTap: () => onPick(c.key));
            },
          ),
        ),
      ],
    );
  }
}

class _CategoryBubble extends StatelessWidget {
  const _CategoryBubble({required this.category, required this.on, required this.onTap});
  final Category category;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 78,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 68,
              height: 68,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: on ? const LinearGradient(colors: [Hp.accentHi, Hp.accentDeep], begin: Alignment.topLeft, end: Alignment.bottomRight) : null,
                color: on ? null : Hp.line(context),
              ),
              child: Container(
                decoration: BoxDecoration(shape: BoxShape.circle, color: Hp.surface2(context), border: Border.all(color: Hp.page(context), width: 2)),
                clipBehavior: Clip.antiAlias,
                child: CachedNetworkImage(
                  imageUrl: Media.category(category.key),
                  fit: BoxFit.cover,
                  errorWidget: (_, __, ___) => Center(child: Text(category.icon ?? '🛍️', style: const TextStyle(fontSize: 26))),
                  placeholder: (_, __) => const SizedBox.shrink(),
                ),
              ),
            ),
            const SizedBox(height: 7),
            Text(
              category.label,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, height: 1.2, fontWeight: on ? FontWeight.w800 : FontWeight.w600, color: on ? Hp.accentHi : Hp.text(context)),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Food near you": the chosen category's shops, under a heading with "Clear".
class _CategoryFocus extends StatelessWidget {
  const _CategoryFocus({required this.category, required this.shops, required this.onClear});
  final Category category;
  final List<Shop> shops;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: _SectionHead(title: '${category.label} near you', subtitle: '${shops.length} ${shops.length == 1 ? 'store' : 'stores'}')),
          InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: onClear,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(color: Hp.tint(context), borderRadius: BorderRadius.circular(999)),
              child: const Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.close_rounded, size: 15, color: Hp.accentHi),
                SizedBox(width: 4),
                Text('Clear', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Hp.accentHi)),
              ]),
            ),
          ),
        ]),
        const SizedBox(height: 14),
        if (shops.isEmpty)
          Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: Text('No ${category.label.toLowerCase()} stores near you yet.', style: TextStyle(fontSize: 14, color: Hp.muted(context))))
        else
          for (final s in shops) Padding(padding: const EdgeInsets.only(bottom: 18), child: _StoreFeatureCard(shop: s)),
      ]),
    );
  }
}

/// A dish the customer has ordered before: photo, name, price and a + that puts one in the cart.
class _ReorderCard extends StatelessWidget {
  const _ReorderCard({required this.item});
  final TrendingItem item;

  void _add(BuildContext context) {
    if (!item.canOrder) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(!item.shopOpen ? '${item.shopName} is closed right now.' : '${item.shopName} does not deliver to you.')));
      return;
    }
    // A dish with required choices needs them picked, which the shop page does.
    if (item.hasChoices || item.shopId.isEmpty) {
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ShopScreen(handle: item.shopHandle)));
      return;
    }
    HapticFeedback.selectionClick();
    Cart.instance.add(
      Shop(id: item.shopId, handle: item.shopHandle, name: item.shopName, category: ''),
      MenuItem(id: item.id, name: item.name, price: item.price, groups: const [], imageUrl: item.imageUrl, veg: item.veg),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 132,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ShopScreen(handle: item.shopHandle))),
        child: Ink(
          decoration: BoxDecoration(
            color: Hp.surface(context),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Hp.line(context)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(17)),
                child: SizedBox(
                  height: 82,
                  width: double.infinity,
                  child: ItemPhoto(url: item.imageUrl, name: item.name),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 8, 0),
                child: Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                ),
              ),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 8, 9),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        item.fromPrice ? 'from ${rupees(item.price)}' : rupees(item.price),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5),
                      ),
                    ),
                    InkWell(
                      onTap: () => _add(context),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(color: item.canOrder ? Hp.accent : Hp.line(context), borderRadius: BorderRadius.circular(10)),
                        child: Icon(Icons.add_rounded, size: 20, color: item.canOrder ? Colors.white : Hp.muted(context)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PromoStrip extends StatefulWidget {
  const _PromoStrip({required this.promos});
  final List<Promo> promos;

  @override
  State<_PromoStrip> createState() => _PromoStripState();
}

class _PromoStripState extends State<_PromoStrip> {
  final _controller = PageController();
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SizedBox(
          height: 114.4,
          child: PageView.builder(
            controller: _controller,
            itemCount: widget.promos.length,
            onPageChanged: (i) => setState(() => _page = i),
            itemBuilder: (_, i) {
              final p = widget.promos[i];
              return Padding(
                padding: EdgeInsets.zero,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(28),
                  child: p.imageUrl != null
                      ? CachedNetworkImage(imageUrl: p.imageUrl!, fit: BoxFit.cover, width: double.infinity)
                      : Container(
                          padding: const EdgeInsets.all(18),
                          decoration: const BoxDecoration(gradient: Hp.headerGradient),
                          alignment: Alignment.bottomLeft,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p.title,
                                style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w900),
                              ),
                              if (p.subtitle != null) Text(p.subtitle!, style: const TextStyle(color: Colors.white70, fontSize: 13)),
                            ],
                          ),
                        ),
                ),
              );
            },
          ),
        ),
        if (widget.promos.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < widget.promos.length; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: i == _page ? 18 : 6,
                    height: 6,
                    decoration: BoxDecoration(color: i == _page ? Hp.accent : Hp.line(context), borderRadius: BorderRadius.circular(3)),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// One dish from the search: its name and price, and which shop sells it.
class DishResultTile extends StatelessWidget {
  const DishResultTile({required this.item});
  final TrendingItem item;

  @override
  Widget build(BuildContext context) {
    final muted = Hp.muted(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Container(
        decoration: BoxDecoration(
          color: Hp.surface(context),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Hp.line(context)),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ShopScreen(handle: item.shopHandle))),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Container(
                    width: 62,
                    height: 62,
                    decoration: BoxDecoration(color: Hp.tint(context), borderRadius: BorderRadius.circular(16)),
                    clipBehavior: Clip.antiAlias,
                    alignment: Alignment.center,
                    child: ItemPhoto(url: item.imageUrl, name: item.name),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            if (item.veg != null) ...[DietMark(veg: item.veg!), const SizedBox(width: 6)],
                            Expanded(
                              child: Text(
                                item.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900, height: 1.2),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          [item.shopName, if (!item.shopOpen) 'Closed now' else if (!item.inRange) 'Not in your area' else if (item.distanceKm != null) '${item.distanceKm} km'].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, color: item.canOrder ? muted : Hp.bad, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(item.fromPrice ? 'from ${rupees(item.price)}' : rupees(item.price), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Small spaced capitals over a large bold title: the heading style of the big delivery apps.
class SectionTitle extends StatelessWidget {
  const SectionTitle({super.key, required this.eyebrow, required this.title});

  /// Kept so existing call sites read the same; the design uses just the bold title.
  final String eyebrow;
  final String title;

  @override
  Widget build(BuildContext context) => Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900, letterSpacing: -0.3, height: 1.15));
}

/// How the website words a shop's delivery on its card.
String _deliveryText(Shop s) {
  if (s.deliveryMode == 'self') return s.baseDeliveryFee == 0 ? 'FREE delivery' : '₹${s.baseDeliveryFee.toStringAsFixed(0)} delivery';
  return 'Delivery fee at checkout';
}

String _distanceText(double km) => km < 1 ? '${(km * 1000).round().clamp(100, 999)} m' : '${km.toStringAsFixed(1)} km';

class ShopCard extends StatelessWidget {
  const ShopCard({required this.shop});
  final Shop shop;

  static const _grey = ColorFilter.matrix(<double>[
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0, 0, 0, 1, 0,
  ]);

  @override
  Widget build(BuildContext context) {
    final closed = !shop.open;
    final far = !shop.inRange;
    final dim = closed || far;
    final muted = Hp.muted(context);

    Widget thumb = SizedBox(width: 92, height: 92, child: ItemPhoto(url: shop.coverUrl, name: shop.name, quiet: true));
    if (dim) thumb = ColorFiltered(colorFilter: _grey, child: thumb);

    final meta = <String>[shop.prepMinutes > 0 ? '${shop.prepMinutes}–${shop.prepMinutes + 10} mins' : 'Quick', if (shop.distanceKm != null) _distanceText(shop.distanceKm!)];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Container(
        decoration: BoxDecoration(
          color: Hp.surface(context),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Hp.line(context)),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ShopScreen(handle: shop.handle, preview: shop),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 92,
                    height: 92,
                    child: Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: SizedBox(width: 92, height: 92, child: thumb),
                        ),
                        if (shop.offerLabel != null && !dim)
                          Positioned(
                            left: 0,
                            top: 8,
                            child: Container(
                              padding: const EdgeInsets.fromLTRB(7, 3, 8, 3),
                              decoration: const BoxDecoration(
                                color: Hp.accent,
                                borderRadius: BorderRadius.only(topRight: Radius.circular(8), bottomRight: Radius.circular(8)),
                              ),
                              child: Text(
                                shop.offerLabel!,
                                style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w900),
                              ),
                            ),
                          ),
                        if (dim)
                          Positioned(
                            left: 6,
                            right: 6,
                            bottom: 6,
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(color: const Color(0xFF0B0716).withValues(alpha: 0.85), borderRadius: BorderRadius.circular(8)),
                              child: Text(
                                closed ? 'Closed' : 'Too far',
                                style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w800),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  shop.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                                ),
                              ),
                            ),
                            HeartButton(shopId: shop.id, size: 20),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            const Icon(Icons.star_rounded, color: Hp.star, size: 16),
                            const SizedBox(width: 3),
                            Text(
                              shop.ratingCount > 0 ? '${shop.rating.toStringAsFixed(1)} (${shop.ratingCount}${shop.ratingCount >= 10 ? '+' : ''})' : 'New',
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            Icon(Icons.schedule_rounded, size: 14, color: muted),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                meta.join(' • '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 13, color: muted, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          shop.freeDeliveryOver != null && shop.deliveryMode != 'self' ? 'Free delivery over ${rupees(shop.freeDeliveryOver!)}' : _deliveryText(shop),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _deliveryText(shop).startsWith('FREE') || shop.freeDeliveryOver != null ? Hp.ok : muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ShopSkeleton extends StatelessWidget {
  const ShopSkeleton();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Hp.surface(context),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Hp.line(context)),
        ),
        child: const Row(
          children: [
            Skeleton(height: 70, width: 70, radius: 20),
            SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [Skeleton(height: 18, width: 160), SizedBox(height: 8), Skeleton(height: 12, width: 100), SizedBox(height: 14), Skeleton(height: 24, width: 150, radius: 999)],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Popular near you": a row of tabs (All and each category) over a row of shop cards, best rated first.
/// A section's heading as the website prints it: the title, and a "See all" link at the right.
class _SectionHead extends StatelessWidget {
  const _SectionHead({required this.title, this.subtitle, this.onSeeAll});
  final String title;
  final String? subtitle;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 19, height: 1.3, fontWeight: FontWeight.w800, letterSpacing: -0.4)),
              if (subtitle != null) Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, height: 1.4, color: Hp.faint(context))),
            ],
          ),
        ),
        if (onSeeAll != null)
          InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: onSeeAll,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: const [
                  Text('See all', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Hp.accentHi)),
                  SizedBox(width: 2),
                  Icon(Icons.chevron_right_rounded, size: 18, color: Hp.accentHi),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Greyscale, for a shop that is closed or out of range.
const _greyscale = ColorFilter.matrix(<double>[
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0,
  0.2126, 0.7152, 0.0722, 0, 0,
  0, 0, 0, 1, 0,
]);

/// A shop's logo in the little plate that overlaps the foot of its photo.
class _Logo extends StatelessWidget {
  const _Logo({required this.shop, required this.size, this.circle = false});
  final Shop shop;
  final double size;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    final surface = Hp.surface(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: surface,
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle ? null : BorderRadius.circular(12),
        border: Border.all(color: surface, width: 1.6),
      ),
      clipBehavior: Clip.antiAlias,
      child: shop.logoUrl == null
          ? Center(
              child: Text(
                shop.name.isEmpty ? '?' : shop.name.characters.first.toUpperCase(),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Hp.accent),
              ),
            )
          : CachedNetworkImage(
              imageUrl: shop.logoUrl!,
              fit: BoxFit.cover,
              errorWidget: (_, __, ___) => const Icon(Icons.storefront, color: Hp.accent),
            ),
    );
  }
}

/// "Closed" / "Too far" over a shop's photo.
class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.fontSize, required this.vertical, required this.horizontal, required this.alpha, required this.weight});
  final String label;
  final double fontSize;
  final double vertical;
  final double horizontal;
  final double alpha;
  final FontWeight weight;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.symmetric(horizontal: horizontal, vertical: vertical),
    decoration: BoxDecoration(
      color: const Color(0xFF1B1046).withValues(alpha: alpha),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      label,
      style: TextStyle(color: const Color(0xFFF7F5FF), fontWeight: weight, fontSize: fontSize, height: 1.33),
    ),
  );
}

/// Popular near you: All / category chips over a swipeable row of shop cards, best rated first.
class _PopularStores extends StatelessWidget {
  const _PopularStores({required this.shops, required this.tab, required this.onTab});
  final List<Shop> shops;
  final String tab;
  final ValueChanged<String> onTab;

  @override
  Widget build(BuildContext context) {
    final tabs = <String, String>{};
    for (final s in shops) {
      if (s.categoryKey.isNotEmpty) tabs.putIfAbsent(s.categoryKey, () => s.category);
    }
    final sorted = [...shops]
      ..sort((a, b) {
        if (a.inRange != b.inRange) return a.inRange ? -1 : 1;
        if (a.open != b.open) return a.open ? -1 : 1;
        final r = b.rating.compareTo(a.rating);
        return r != 0 ? r : b.totalOrders.compareTo(a.totalOrders);
      });
    final shown = tab.isEmpty ? sorted : sorted.where((s) => s.categoryKey == tab).toList();
    return Padding(
      padding: const EdgeInsets.only(top: 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _SectionHead(title: 'Popular near you', subtitle: 'Top rated shops around you', onSeeAll: () => shellTab.value = tabCategories),
          ),
          if (tabs.length > 1) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 34,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  _TabChip(label: 'All', on: tab.isEmpty, onTap: () => onTab('')),
                  for (final e in tabs.entries) _TabChip(label: e.value, on: tab == e.key, onTap: () => onTab(e.key)),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          SizedBox(
            height: 232,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: shown.length,
              separatorBuilder: (_, __) => const SizedBox(width: 14),
              itemBuilder: (_, i) => SizedBox(width: 258, child: _ShopTile(shop: shown[i], photoHeight: 140)),
            ),
          ),
        ],
      ),
    );
  }
}

class _TabChip extends StatelessWidget {
  const _TabChip({required this.label, required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: on ? Hp.accent : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: on ? Hp.accent : Hp.lineStrong(context)),
        ),
        child: Text(
          label,
          style: TextStyle(fontWeight: on ? FontWeight.w700 : FontWeight.w600, fontSize: 13, color: on ? Colors.white : Hp.muted(context)),
        ),
      ),
    ),
  );
}

void _openShop(BuildContext context, Shop shop) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ShopScreen(handle: shop.handle, preview: shop)));

/// A shop's photo with what sits on it: rating, heart, offer, and Closed / Too far.
class _ShopPhoto extends StatelessWidget {
  const _ShopPhoto({required this.shop, required this.height});
  final Shop shop;
  final double height;

  @override
  Widget build(BuildContext context) {
    final closed = !shop.open;
    final dim = closed || !shop.inRange;
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: Hp.surface2(context)),
            ColorFiltered(
              colorFilter: dim ? _greyscale : const ColorFilter.mode(Colors.transparent, BlendMode.dst),
              child: ItemPhoto(url: shop.coverUrl, name: shop.name, quiet: true),
            ),
            // A soft shade at the foot so the offer reads on any photo.
            const Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 64,
              child: DecoratedBox(
                decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x000D0A17), Color(0x990D0A17)])),
              ),
            ),
            Positioned(
              left: 10,
              top: 10,
              child: Container(
                padding: const EdgeInsets.fromLTRB(7, 3, 9, 3),
                decoration: BoxDecoration(color: const Color(0xE60D0A17), borderRadius: BorderRadius.circular(999)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.star_rounded, color: Hp.star, size: 14),
                  const SizedBox(width: 3),
                  Text(
                    shop.ratingCount > 0 ? shop.rating.toStringAsFixed(1) : 'New',
                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800, height: 1.3),
                  ),
                ]),
              ),
            ),
            Positioned(
              right: 8,
              top: 8,
              child: Container(
                width: 32,
                height: 32,
                decoration: const BoxDecoration(color: Color(0xB30D0A17), shape: BoxShape.circle),
                child: Center(child: HeartButton(shopId: shop.id, size: 17)),
              ),
            ),
            if (dim)
              Positioned(
                left: 10,
                bottom: 10,
                child: _StatusPill(label: closed ? 'Closed now' : 'Too far to deliver', fontSize: 12, vertical: 4, horizontal: 10, alpha: 0.9, weight: FontWeight.w700),
              )
            else if (shop.offerLabel != null)
              Positioned(
                left: 10,
                bottom: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(gradient: const LinearGradient(colors: [Hp.accent, Hp.accentDeep]), borderRadius: BorderRadius.circular(8)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.local_offer_rounded, color: Colors.white, size: 12),
                    const SizedBox(width: 4),
                    Text(shop.offerLabel!, style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800)),
                  ]),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Time, distance and delivery, in one quiet line.
class _ShopMeta extends StatelessWidget {
  const _ShopMeta({required this.shop});
  final Shop shop;

  @override
  Widget build(BuildContext context) {
    final faint = Hp.faint(context);
    final free = shop.deliveryMode == 'self' ? shop.baseDeliveryFee == 0 : false;
    final delivery = shop.freeDeliveryOver != null && shop.deliveryMode != 'self' ? 'Free over ${rupees(shop.freeDeliveryOver!)}' : _deliveryText(shop);
    final style = TextStyle(fontSize: 12.5, height: 1.3, color: faint, fontWeight: FontWeight.w600);
    return Row(
      children: [
        Icon(Icons.schedule_rounded, size: 14, color: faint),
        const SizedBox(width: 4),
        Text(shop.prepMinutes > 0 ? '${shop.prepMinutes}–${shop.prepMinutes + 10} min' : 'Quick', style: style),
        if (shop.distanceKm != null) ...[
          Text('  ·  ', style: style),
          Text(_distanceText(shop.distanceKm!), style: style),
        ],
        Text('  ·  ', style: style),
        Flexible(
          child: Text(
            delivery,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style.copyWith(color: free || shop.freeDeliveryOver != null ? Hp.ok : faint),
          ),
        ),
      ],
    );
  }
}

/// A shop: its photo on top, then logo, name, what it sells, and time and delivery. No box around it, so the photo leads.
class _ShopTile extends StatelessWidget {
  const _ShopTile({required this.shop, required this.photoHeight});
  final Shop shop;
  final double photoHeight;

  @override
  Widget build(BuildContext context) {
    final tags = shop.displayTags.take(3).join(' · ');
    final sub = tags.isNotEmpty ? tags : ((shop.subtitle ?? '').isNotEmpty ? shop.subtitle! : shop.category);
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => _openShop(context, shop),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ShopPhoto(shop: shop, height: photoHeight),
          const SizedBox(height: 10),
          Row(
            children: [
              _Logo(shop: shop, size: 34, circle: true),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(shop.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15.5, height: 1.3, fontWeight: FontWeight.w800, letterSpacing: -0.2)),
                    if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, height: 1.35, color: Hp.muted(context))),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          _ShopMeta(shop: shop),
        ],
      ),
    );
  }
}

/// A full-width store in "All stores": a big photo, then the shop's details.
class _StoreFeatureCard extends StatelessWidget {
  const _StoreFeatureCard({required this.shop});
  final Shop shop;

  @override
  Widget build(BuildContext context) => _ShopTile(shop: shop, photoHeight: 170);
}

/// "Trending products": product cards with a big photo and a + to add, in one swipeable row.
class _TrendingProducts extends StatelessWidget {
  const _TrendingProducts({required this.items});
  final List<TrendingItem> items;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _SectionHead(title: 'Trending products', subtitle: 'What people are ordering', onSeeAll: () => shellTab.value = tabCategories),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 236,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (_, i) => _ProductCard(item: items[i]),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({required this.item});
  final TrendingItem item;

  void _add(BuildContext context) {
    if (!item.canOrder) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(!item.shopOpen ? '${item.shopName} is closed right now.' : '${item.shopName} does not deliver to you.')));
      return;
    }
    // A dish with required choices needs them picked, which the shop page does.
    if (item.hasChoices || item.shopId.isEmpty) {
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ShopScreen(handle: item.shopHandle)));
      return;
    }
    HapticFeedback.selectionClick();
    Cart.instance.add(
      Shop(id: item.shopId, handle: item.shopHandle, name: item.shopName, category: ''),
      MenuItem(id: item.id, name: item.name, price: item.price, groups: const [], imageUrl: item.imageUrl, veg: item.veg),
    );
  }

  @override
  Widget build(BuildContext context) {
    const w = 142.0;
    return SizedBox(
      width: w,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ShopScreen(handle: item.shopHandle))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: w,
              height: w,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: ColoredBox(color: Hp.surface2(context), child: ItemPhoto(url: item.imageUrl, name: item.name)),
                    ),
                  ),
                  if (item.veg != null) Positioned(left: 8, top: 8, child: DietMark(veg: item.veg!)),
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: Material(
                      color: item.canOrder ? Colors.white : Hp.surface2(context),
                      shape: const CircleBorder(),
                      elevation: 2,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => _add(context),
                        child: SizedBox(width: 34, height: 34, child: Icon(Icons.add_rounded, size: 22, color: item.canOrder ? Hp.accentDeep : Hp.faint(context))),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              item.fromPrice ? 'from ${rupees(item.price)}' : rupees(item.price),
              maxLines: 1,
              style: const TextStyle(fontSize: 15, height: 1.3, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 2),
            Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, height: 1.3, fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(item.shopName, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, height: 1.3, color: Hp.faint(context))),
          ],
        ),
      ),
    );
  }
}

/// A store in the two-column "All stores" grid: photo with its category badge, heart and Closed pill, then name, rating
/// and what it is known for.
class StoreGridCard extends StatelessWidget {
  const StoreGridCard({super.key, required this.shop});
  final Shop shop;

  static Color _badge(String? hex) {
    final h = (hex ?? '').replaceFirst('#', '');
    if (h.length == 6) {
      final v = int.tryParse(h, radix: 16);
      if (v != null) return Color(0xFF000000 | v);
    }
    return const Color(0xFFF97316);
  }

  @override
  Widget build(BuildContext context) {
    final faint = Hp.faint(context);
    final closed = !shop.open;
    final far = !shop.inRange;
    final dim = closed || far;
    final sub = (shop.subtitle ?? '').isNotEmpty ? shop.subtitle! : shop.category;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ShopScreen(handle: shop.handle, preview: shop),
        ),
      ),
      child: Ink(
        decoration: BoxDecoration(
          color: Hp.surface(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Hp.line(context).withValues(alpha: 0.8), width: 0.8),
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(15),
                child: SingleChildScrollView(
                  physics: const NeverScrollableScrollPhysics(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        height: 128,
                        width: double.infinity,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            ColoredBox(color: Hp.surface2(context)),
                            ColorFiltered(
                              colorFilter: dim ? _greyscale : const ColorFilter.mode(Colors.transparent, BlendMode.dst),
                              child: ItemPhoto(url: shop.coverUrl, name: shop.name, quiet: true),
                            ),
                            if (shop.category.isNotEmpty)
                              Positioned(
                                left: 10,
                                top: 10,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                  decoration: BoxDecoration(color: _badge(shop.categoryColor), borderRadius: BorderRadius.circular(999)),
                                  child: Text(
                                    shop.category,
                                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w500, fontSize: 13, height: 1.33),
                                  ),
                                ),
                              ),
                            Positioned(
                              right: 10,
                              top: 10,
                              child: Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(color: const Color(0xFF1B1046).withValues(alpha: 0.4), shape: BoxShape.circle),
                                child: Center(child: HeartButton(shopId: shop.id, size: 16)),
                              ),
                            ),
                            if (dim)
                              Positioned(
                                right: 10,
                                bottom: 60,
                                child: _StatusPill(label: closed ? 'Closed' : 'Too far', fontSize: 13, vertical: 4, horizontal: 12, alpha: 0.75, weight: FontWeight.w500),
                              ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 28, 12, 0),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                shop.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 14, height: 1.43, fontWeight: FontWeight.w600),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(Icons.star_rounded, color: Hp.star, size: 12),
                            const SizedBox(width: 4),
                            Text(shop.ratingCount > 0 ? shop.rating.toStringAsFixed(1) : 'New', style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 13, height: 1.33)),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 2, 12, 0),
                        child: Text(
                          sub,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, height: 1.33, color: Hp.muted(context)),
                        ),
                      ),
                      if (shop.displayTags.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                          child: Wrap(
                            spacing: 4,
                            runSpacing: 4,
                            children: [
                              for (final t in shop.displayTags.take(2))
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(color: Hp.surface2(context), borderRadius: BorderRadius.circular(999)),
                                  child: Text(
                                    t,
                                    style: TextStyle(fontSize: 11, height: 1.5, fontWeight: FontWeight.w500, color: Hp.muted(context)),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                        child: Wrap(
                          spacing: 10,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.schedule_rounded, size: 14, color: faint),
                                const SizedBox(width: 4),
                                Text(shop.prepMinutes > 0 ? '${shop.prepMinutes} – ${shop.prepMinutes + 10} min' : 'Quick', style: TextStyle(fontSize: 13, height: 1.33, color: faint)),
                              ],
                            ),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 138),
                              child: Text(
                                shop.freeDeliveryOver != null && shop.deliveryMode != 'self' ? 'Free over ${rupees(shop.freeDeliveryOver!)}' : 'Delivery fee at checkout',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 13, height: 1.33, color: faint),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(left: 12, top: 104, child: _Logo(shop: shop, size: 44)),
          ],
        ),
      ),
    );
  }
}
