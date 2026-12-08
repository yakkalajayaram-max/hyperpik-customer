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
import '../../core/design.dart';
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
  StreamSubscription<Object?>? _authSub;
  String? _userId = Api.user?.id;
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
    // Signing in or out on another tab (Account) must redraw the header here: the bell and its count, or "Log in".
    _authSub = Api.db.auth.onAuthStateChange.listen((_) {
      final id = Api.user?.id;
      if (id == _userId || !mounted) return;
      _userId = id;
      // The feed holds this customer's own rows ("Order it again"): drop those at once, so they never outlive the sign-in.
      // The shops stay on screen while it reloads.
      setState(() {
        _unread = 0;
        _data = _data?.withoutCustomer();
      });
      _load();
    });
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
    _authSub?.cancel();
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
                  padding: const EdgeInsets.fromLTRB(16, 22, 16, 14),
                  child: SectionHead(title: 'Stores', subtitle: 'Matching "$_query"'),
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
                  itemBuilder: (_, i) => Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), child: ShopTile(shop: shops[i], photoHeight: 170)),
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
                    child: SectionHead(title: 'All stores', subtitle: '${shops.length} ${shops.length == 1 ? 'store' : 'stores'} on Hyperpik'),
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
          child: SectionHead(title: 'Shop by category'),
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
                child: Media.tileAsset(category.key) != null
                    ? Image.asset(Media.tileAsset(category.key)!, fit: BoxFit.cover, cacheWidth: 200, gaplessPlayback: true)
                    : CachedNetworkImage(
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
          Expanded(child: SectionHead(title: '${category.label} near you', subtitle: '${shops.length} ${shops.length == 1 ? 'store' : 'stores'}')),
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

class ShopSkeleton extends StatelessWidget {
  const ShopSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Skeleton(height: 170, radius: 20),
          SizedBox(height: 12),
          Row(children: [
            Skeleton(height: 34, width: 34, radius: 999),
            SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Skeleton(height: 15, width: 150), SizedBox(height: 6), Skeleton(height: 11, width: 110)])),
          ]),
          SizedBox(height: 10),
          Skeleton(height: 11, width: 190),
        ],
      ),
    );
  }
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
            child: SectionHead(title: 'Popular near you', subtitle: 'Top rated shops around you', onSeeAll: () => shellTab.value = tabCategories),
          ),
          if (tabs.length > 1) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 34,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  PillTab(label: 'All', on: tab.isEmpty, onTap: () => onTab('')),
                  for (final e in tabs.entries) PillTab(label: e.value, on: tab == e.key, onTap: () => onTab(e.key)),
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
              itemBuilder: (_, i) => SizedBox(width: 258, child: ShopTile(shop: shown[i], photoHeight: 140)),
            ),
          ),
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
  Widget build(BuildContext context) => ShopTile(shop: shop, photoHeight: 170);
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
            child: SectionHead(title: 'Trending products', subtitle: 'What people are ordering', onSeeAll: () => shellTab.value = tabCategories),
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

