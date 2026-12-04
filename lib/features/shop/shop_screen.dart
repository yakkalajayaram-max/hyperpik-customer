import '../reservations/reservations_screens.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/cart.dart';
import '../../core/cart_dock.dart';
import '../../core/design.dart';
import '../../core/item_photo.dart';
import '../../core/models.dart';
import '../../core/place.dart';
import '../../core/site_chrome.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'product/product_screen.dart';

class ShopScreen extends StatefulWidget {
  const ShopScreen({super.key, required this.handle, this.preview});
  final String handle;

  /// What the list already knew, shown while the menu loads.
  final Shop? preview;

  @override
  State<ShopScreen> createState() => _ShopScreenState();
}

typedef _Section = ({MenuCategory category, List<MenuItem> items});

/// One row of the menu list: a section heading or a dish.
sealed class _Entry {}

class _Heading extends _Entry {
  _Heading(this.section);
  final _Section section;
}

class _Dish extends _Entry {
  _Dish(this.item);
  final MenuItem item;
}

class _ShopScreenState extends State<ShopScreen> {
  // Rows have fixed heights, so a section's place in the scroll is known exactly without building the rows before it.
  static const _headingExtent = 74.0;
  static const _dishExtent = 164.0;
  static const _chipBarExtent = 52.0;

  ShopMenu? _menu;
  String? _error;
  bool _vegOnly = false;
  final _searchCtl = TextEditingController();
  String _query = '';
  String _activeId = '';

  final _scroll = ScrollController();
  final _listAnchor = GlobalKey();

  @override
  void initState() {
    super.initState();
    _load();
    _scroll.addListener(_track);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _searchCtl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final p = Place.instance;
      final m = await Api.shop(widget.handle, lat: p.isCurrent ? p.lat : null, lng: p.isCurrent ? p.lng : null);
      if (mounted) setState(() => _menu = m);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  String? _blockedReason(Shop shop) => shop.canOrder ? null : (!shop.open ? (shop.closedReason ?? 'This shop is closed right now.') : 'This shop does not deliver to your location.');

  /// The product page, arranged for what this shop sells (see ProductScreen). It adds to the cart itself.
  Future<void> _open(Shop shop, MenuItem item) async {
    final menu = _menu;
    if (menu == null) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ProductScreen(item: item, menu: menu, canOrder: shop.canOrder, blockedReason: _blockedReason(shop))));
  }

  /// The ADD button: a plain dish goes straight in; one with choices opens its page for them.
  void _add(Shop shop, MenuItem item) {
    final blocked = _blockedReason(shop);
    if (blocked != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(blocked)));
      return;
    }
    if (item.hasChoices) {
      _open(shop, item);
    } else {
      Cart.instance.add(shop, item);
    }
  }

  /// Items grouped under their category heading, in the shop's own order; dishes with no category go under "More".
  List<_Section> _sections(ShopMenu m) {
    final words = _query.trim().toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    bool matches(MenuItem i) {
      if (words.isEmpty) return true;
      final hay = '${i.name} ${i.description ?? ''} ${i.portion ?? ''} ${i.product?.brand ?? ''}'.toLowerCase();
      return words.every(hay.contains);
    }

    bool keep(MenuItem i) => (!_vegOnly || i.veg == true) && matches(i);
    final out = <_Section>[];
    final known = <String>{};
    for (final c in m.categories) {
      known.add(c.id);
      final items = m.items.where((i) => i.categoryId == c.id && keep(i)).toList();
      if (items.isNotEmpty) out.add((category: c, items: items));
    }
    final rest = m.items.where((i) => (i.categoryId == null || !known.contains(i.categoryId)) && keep(i)).toList();
    if (rest.isNotEmpty) out.add((category: MenuCategory(id: '_other', name: 'More'), items: rest));
    return out;
  }

  List<_Entry> _entries(List<_Section> sections) => [
        for (final s in sections) ...[_Heading(s), for (final i in s.items) _Dish(i)],
      ];

  double _extentOf(_Entry e) => e is _Heading ? _headingExtent : _dishExtent;

  /// Where each section starts, measured from the top of the list.
  Map<String, double> _starts(List<_Section> sections) {
    final out = <String, double>{};
    var y = 0.0;
    for (final s in sections) {
      out[s.category.id] = y;
      y += _headingExtent + s.items.length * _dishExtent;
    }
    return out;
  }

  /// How far below the top of the screen the list's first row currently is, in scroll terms.
  double? _listTop() {
    final ctx = _listAnchor.currentContext;
    final box = ctx?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !_scroll.hasClients) return null;
    return _scroll.offset + box.localToGlobal(Offset.zero).dy;
  }

  double get _pinnedHeight => MediaQuery.of(context).padding.top + _chipBarExtent;

  /// Highlights the section that is under the pinned bars, so the chips follow the scroll.
  void _track() {
    final m = _menu;
    final top = _listTop();
    if (m == null || top == null) return;
    final sections = _sections(m);
    if (sections.isEmpty) return;
    final starts = _starts(sections);
    final y = _scroll.offset + _pinnedHeight + 12 - top;
    var current = sections.first.category.id;
    for (final s in sections) {
      if (starts[s.category.id]! <= y) current = s.category.id;
    }
    if (current != _activeId && mounted) setState(() => _activeId = current);
  }

  void _jumpTo(List<_Section> sections, String id) {
    final top = _listTop();
    final start = _starts(sections)[id];
    if (top == null || start == null || !_scroll.hasClients) return;
    final target = (top + start - _pinnedHeight).clamp(0.0, _scroll.position.maxScrollExtent);
    _activeId = id;
    _scroll.animateTo(target, duration: const Duration(milliseconds: 380), curve: Curves.easeOutCubic);
    setState(() {});
  }

  /// The "Menu" button: every section with its count, tap to go there.
  void _showSections(List<_Section> sections) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.75),
        child: Container(
          decoration: BoxDecoration(color: Hp.surface(ctx), borderRadius: const BorderRadius.vertical(top: Radius.circular(16)), border: Border.all(color: Hp.line(ctx), width: 0.8)),
          clipBehavior: Clip.antiAlias,
          child: SafeArea(
            top: false,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Hp.line(ctx), width: 0.8))),
                child: Row(children: [
                  const Expanded(child: Text('Menu', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700))),
                  InkWell(onTap: () => Navigator.pop(ctx), customBorder: const CircleBorder(), child: SizedBox(width: 32, height: 32, child: Icon(Icons.close_rounded, size: 16, color: Hp.muted(ctx)))),
                ]),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  children: [
                    for (var i = 0; i < sections.length; i++)
                      InkWell(
                        onTap: () {
                          Navigator.pop(ctx);
                          _jumpTo(sections, sections[i].category.id);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          decoration: BoxDecoration(
                            color: sections[i].category.id == _activeId ? Hp.tint(ctx) : null,
                            border: i == sections.length - 1 ? null : Border(bottom: BorderSide(color: Hp.line(ctx), width: 0.8)),
                          ),
                          child: Row(children: [
                            Expanded(child: Text(sections[i].category.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: sections[i].category.id == _activeId ? FontWeight.w600 : FontWeight.w500, color: sections[i].category.id == _activeId ? Hp.accentHi : null))),
                            const SizedBox(width: 12),
                            Text('${sections[i].items.length}', style: TextStyle(fontSize: 13, color: Hp.faint(ctx))),
                          ]),
                        ),
                      ),
                  ],
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final menu = _menu;
    final shop = menu?.shop ?? widget.preview;
    final sections = menu == null ? <_Section>[] : _sections(menu);
    final entries = _entries(sections);
    final anyVeg = menu?.items.any((i) => i.veg != null) ?? false;
    final active = sections.isEmpty ? '' : (sections.any((s) => s.category.id == _activeId) ? _activeId : sections.first.category.id);

    return Scaffold(
      bottomNavigationBar: pushedNavBar(context),
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      floatingActionButton: sections.isEmpty
          ? null
          : ValueListenableBuilder<double>(
              valueListenable: dockExtent,
              builder: (_, extent, child) => Padding(padding: EdgeInsets.only(bottom: extent), child: child),
              child: InkWell(
                onTap: () => _showSections(sections),
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  decoration: BoxDecoration(color: Hp.accent, borderRadius: BorderRadius.circular(999), boxShadow: const [BoxShadow(color: Hp.glow, blurRadius: 24, offset: Offset(0, 8))]),
                  child: const Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.restaurant_menu_rounded, size: 16, color: Colors.white),
                    SizedBox(width: 8),
                    Text('Menu', style: TextStyle(fontSize: 14, height: 1.43, fontWeight: FontWeight.w700, color: Colors.white)),
                  ]),
                ),
              ),
            ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (_error != null) ...[
              SliverToBoxAdapter(child: _ShopHero(shop: shop)),
              SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.all(32), child: Column(children: [Text(_error!, textAlign: TextAlign.center), const SizedBox(height: 12), FilledButton(onPressed: _load, child: const Text('Try again'))]))),
            ]
            else ...[
              SliverToBoxAdapter(child: _ShopHero(shop: shop)),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (shop != null) ...[
                      if (menu != null && menu.items.isNotEmpty) ...[_ProductSearch(controller: _searchCtl, onChanged: (v) => setState(() => _query = v)), const SizedBox(height: 14)],
                      if (shop.reservationsEnabled) ...[
                        _BookTable(shop: shop),
                        const SizedBox(height: 12),
                      ],
                      if (shop.loyaltyEnabled && shop.loyaltyEarnPercent > 0) ...[
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(color: Hp.tint(context), borderRadius: BorderRadius.circular(16)),
                          child: Text('Earn ${shop.loyaltyEarnPercent.toStringAsFixed(shop.loyaltyEarnPercent % 1 == 0 ? 0 : 1)}% back as points on every order, and spend them here.', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                        ),
                        const SizedBox(height: 12),
                      ],
                      _SoldBy(name: shop.name),
                      const SizedBox(height: 16),
                      if (!shop.canOrder)
                        Container(
                          margin: const EdgeInsets.only(bottom: 24),
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          decoration: BoxDecoration(color: Hp.surface2(context), borderRadius: BorderRadius.circular(16), border: Border.all(color: Hp.line(context), width: 0.8)),
                          child: Text(!shop.open ? (shop.closedReason ?? 'Closed right now') : 'This shop does not deliver to your location.', style: TextStyle(fontSize: 14, height: 1.43, color: Hp.muted(context))),
                        ),
                    ],
                    if (menu == null) const _MenuSkeleton(),
                  ]),
                ),
              ),
              if (menu != null && sections.isEmpty && !_vegOnly && _query.trim().isEmpty)
                SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), child: Text("This store hasn't added their products yet.", style: TextStyle(fontSize: 14, color: Hp.faint(context))))),
              if (menu != null && (sections.isNotEmpty || _vegOnly || _query.trim().isNotEmpty)) ...[
                // The sections as chips, pinned under the header: tap to go to one; they follow you as you scroll.
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _ChipBar(
                    extent: _chipBarExtent,
                    child: Container(
                      decoration: BoxDecoration(color: Hp.page(context), border: Border(bottom: BorderSide(color: Hp.line(context).withValues(alpha: 0.6), width: 0.8))),
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                        children: [
                          if (anyVeg)
                            _Chip(
                              label: 'Veg only',
                              leading: const DietMark(veg: true),
                              on: _vegOnly,
                              onTap: () => setState(() => _vegOnly = !_vegOnly),
                            ),
                          for (final s in sections) _Chip(label: s.category.name, on: s.category.id == active, onTap: () => _jumpTo(sections, s.category.id)),
                        ],
                      ),
                    ),
                  ),
                ),
                SliverToBoxAdapter(child: SizedBox(key: _listAnchor, height: 0)),
                if (sections.isEmpty)
                  SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.all(48), child: Center(child: Text(_query.trim().isNotEmpty ? 'Nothing here matches "${_query.trim()}".' : 'No vegetarian dishes here.'))))
                else
                  SliverVariedExtentList(
                    itemExtentBuilder: (i, _) => _extentOf(entries[i]),
                    delegate: SliverChildBuilderDelegate(
                      (context, i) {
                        final e = entries[i];
                        if (e is _Heading) return _SectionHeading(name: e.section.category.name, count: e.section.items.length);
                        final item = (e as _Dish).item;
                        return _DishRow(item: item, shop: menu.shop, onOpen: () => _open(menu.shop, item), onAdd: () => _add(menu.shop, item));
                      },
                      childCount: entries.length,
                    ),
                  ),
                // The extras come after the products: what the shop is offering, then who it is.
                if (menu.offers.isNotEmpty) SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.only(top: 16, bottom: 8), child: _OffersCarousel(offers: menu.offers))),
                SliverToBoxAdapter(child: _Licences(menu: menu)),
              ],
            ],
            const SliverToBoxAdapter(child: DockSpacer(base: 112)),
          ],
        ),
      ),
    );
  }
}

class _ChipBar extends SliverPersistentHeaderDelegate {
  _ChipBar({required this.extent, required this.child});
  final double extent;
  final Widget child;

  @override
  double get minExtent => extent;
  @override
  double get maxExtent => extent;
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => child;
  @override
  bool shouldRebuild(covariant _ChipBar old) => true;
}

/// A section chip in the pinned bar: the home's pill tabs, filled purple when it is the section on screen.
class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.on, required this.onTap, this.leading});
  final String label;
  final bool on;
  final VoidCallback onTap;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? Hp.accent : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: on ? Hp.accent : Hp.lineStrong(context)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (leading != null) ...[leading!, const SizedBox(width: 6)],
            Text(label, style: TextStyle(fontSize: 13, fontWeight: on ? FontWeight.w700 : FontWeight.w600, color: on ? Colors.white : Hp.muted(context))),
          ]),
        ),
      ),
    );
  }
}

/// A round button that sits on the cover photo: back, or the heart.
class _PhotoButton extends StatelessWidget {
  const _PhotoButton({required this.child, this.onTap, this.tooltip});
  final Widget child;
  final VoidCallback? onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final b = Material(
      color: const Color(0xB30D0A17),
      shape: const CircleBorder(),
      child: InkWell(customBorder: const CircleBorder(), onTap: onTap, child: SizedBox(width: 40, height: 40, child: Center(child: child))),
    );
    return tooltip == null ? b : Tooltip(message: tooltip!, child: b);
  }
}

/// The top of a shop: its cover photo edge to edge (the shop's name on purple when it has none), back and heart on it,
/// the logo overlapping its foot, then the name, what it sells, and rating, time and delivery as pills. As the home's
/// shop cards, so opening a shop feels like the card growing into the page.
class _ShopHero extends StatelessWidget {
  const _ShopHero({required this.shop});
  final Shop? shop;

  String _delivery(Shop s) {
    if (s.freeDeliveryOver != null && s.deliveryMode != 'self') return 'Free over ${rupees(s.freeDeliveryOver!)}';
    return deliveryText(s);
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    final s = shop;
    final dim = s != null && !s.canOrder;
    final photoH = 196.0 + top;
    final about = (s?.description ?? '').trim();
    final tags = s == null ? '' : s.displayTags.take(4).join(' · ');
    final sub = s == null ? '' : (tags.isNotEmpty ? tags : ((s.subtitle ?? '').isNotEmpty ? s.subtitle! : s.category));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        height: photoH + 34,
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: photoH,
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
              child: Stack(fit: StackFit.expand, children: [
                ColoredBox(color: Hp.surface2(context)),
                if (s != null)
                  ColorFiltered(
                    colorFilter: dim ? kGreyscale : const ColorFilter.mode(Colors.transparent, BlendMode.dst),
                    child: ItemPhoto(url: s.coverUrl, name: s.name, quiet: true),
                  ),
                // Shade at the top for the buttons and the clock, and at the foot so the logo stands out.
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: [0, 0.3, 0.65, 1],
                      colors: [Color(0x990D0A17), Color(0x000D0A17), Color(0x000D0A17), Color(0x8C0D0A17)],
                    ),
                  ),
                ),
                if (s != null && dim)
                  Positioned(
                    right: 16,
                    bottom: 14,
                    child: StatusPill(label: !s.open ? 'Closed now' : 'Too far to deliver', fontSize: 12.5, vertical: 5, horizontal: 12, alpha: 0.92, weight: FontWeight.w700),
                  )
                else if (s?.offerLabel != null)
                  Positioned(
                    right: 16,
                    bottom: 14,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(gradient: const LinearGradient(colors: [Hp.accent, Hp.accentDeep]), borderRadius: BorderRadius.circular(8)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.local_offer_rounded, color: Colors.white, size: 13),
                        const SizedBox(width: 5),
                        Text(s!.offerLabel!, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
                      ]),
                    ),
                  ),
              ]),
            ),
          ),
          Positioned(
            left: 12,
            top: top + 8,
            child: _PhotoButton(tooltip: 'Back', onTap: () => Navigator.of(context).maybePop(), child: const Icon(Icons.arrow_back_rounded, color: Colors.white, size: 21)),
          ),
          if (s != null) Positioned(right: 12, top: top + 8, child: _PhotoButton(child: HeartButton(shopId: s.id, onDark: true, size: 20))),
          if (s != null)
            Positioned(
              left: 16,
              bottom: 0,
              child: Container(
                decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 14, offset: const Offset(0, 4))]),
                child: ShopLogo(shop: s, size: 68, circle: true),
              ),
            ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: s == null
            ? const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Skeleton(height: 22, width: 200), SizedBox(height: 8), Skeleton(height: 13, width: 150)])
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.name, style: const TextStyle(fontSize: 24, height: 1.2, fontWeight: FontWeight.w800, letterSpacing: -0.6)),
                if (sub.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, height: 1.4, color: Hp.muted(context))),
                ],
                const SizedBox(height: 14),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  _Fact(icon: Icons.star_rounded, iconColor: Hp.star, text: s.ratingCount > 0 ? s.rating.toStringAsFixed(1) : 'New', sub: s.ratingCount > 0 ? '${s.ratingCount} ratings' : null),
                  _Fact(icon: Icons.schedule_rounded, text: s.prepMinutes > 0 ? '${s.prepMinutes}–${s.prepMinutes + 10} min' : 'Quick'),
                  if (s.distanceKm != null) _Fact(icon: Icons.near_me_rounded, text: distanceText(s.distanceKm!)),
                  _Fact(icon: Icons.delivery_dining_rounded, text: _delivery(s), good: s.freeDeliveryOver != null || (s.deliveryMode == 'self' && s.baseDeliveryFee == 0)),
                ]),
                if (about.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(about, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, height: 1.5, color: Hp.muted(context))),
                ],
                if ((s.addressLine ?? '').isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(padding: const EdgeInsets.only(top: 2), child: Icon(Icons.location_on_outlined, size: 15, color: Hp.faint(context))),
                    const SizedBox(width: 6),
                    Expanded(child: Text(s.addressLine!, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, height: 1.45, color: Hp.faint(context)))),
                  ]),
                ],
              ]),
      ),
    ]);
  }
}

/// One fact about the shop in a soft pill: rating, time, distance, delivery.
class _Fact extends StatelessWidget {
  const _Fact({required this.icon, required this.text, this.sub, this.iconColor, this.good = false});
  final IconData icon;
  final String text;
  final String? sub;
  final Color? iconColor;
  final bool good;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(color: Hp.surface(context), borderRadius: BorderRadius.circular(999), border: Border.all(color: Hp.line(context))),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 15, color: iconColor ?? (good ? Hp.ok : Hp.faint(context))),
        const SizedBox(width: 5),
        Text(text, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: good ? Hp.ok : Hp.text(context))),
        if (sub != null) Text('  $sub', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: Hp.faint(context))),
      ]),
    );
  }
}

/// "Sold by X. Hyperpik lists this store and collects payment on their behalf." as the website says it.
class _SoldBy extends StatelessWidget {
  const _SoldBy({required this.name});
  final String name;

  @override
  Widget build(BuildContext context) {
    final faint = Hp.faint(context);
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(padding: const EdgeInsets.only(top: 1), child: Icon(Icons.verified_outlined, size: 14, color: faint)),
      const SizedBox(width: 6),
      Expanded(
        child: Text.rich(
          TextSpan(style: TextStyle(fontSize: 12, height: 1.4, color: faint), children: [
            const TextSpan(text: 'Sold by '),
            TextSpan(text: name, style: TextStyle(fontWeight: FontWeight.w700, color: Hp.muted(context))),
            const TextSpan(text: '. Hyperpik lists this store and collects payment on their behalf.'),
          ]),
        ),
      ),
    ]);
  }
}

class _MenuSkeleton extends StatelessWidget {
  const _MenuSkeleton();

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Skeleton(height: 20, width: 140),
      const SizedBox(height: 16),
      for (var i = 0; i < 3; i++)
        const Padding(
          padding: EdgeInsets.only(bottom: 16),
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Skeleton(height: 16, width: 160), SizedBox(height: 10), Skeleton(height: 14, width: 60), SizedBox(height: 10), Skeleton(height: 12, width: 200)])),
            SizedBox(width: 16),
            Skeleton(height: 112, width: 112, radius: 16),
          ]),
        ),
    ]);
  }
}

/// A section of the menu: its name, and how many items, as the home's section titles.
class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.name, required this.count});
  final String name;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 6),
      child: SectionHead(title: name, subtitle: '$count ${count == 1 ? 'item' : 'items'}'),
    );
  }
}

/// A dish the way food apps list it: its name, price and description on the left, a photo on the right with ADD on its foot.
class _DishRow extends StatelessWidget {
  const _DishRow({required this.item, required this.shop, required this.onOpen, required this.onAdd});
  final MenuItem item;
  final Shop shop;
  final VoidCallback onOpen;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final price = item.fromPrice;
    final muted = Hp.muted(context);
    final desc = (item.description ?? '').trim();
    return InkWell(
      onTap: onOpen,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.only(top: 14),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Hp.line(context).withValues(alpha: 0.6), width: 0.8))),
        child: Opacity(
          opacity: item.available ? 1 : 0.55,
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    if (item.veg != null) ...[DietMark(veg: item.veg!), const SizedBox(width: 8)],
                    if (item.bestseller)
                      Row(children: [
                        const Icon(Icons.local_fire_department_rounded, size: 14, color: Hp.star),
                        const SizedBox(width: 2),
                        Text('Bestseller', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Hp.star)),
                      ]),
                  ]),
                  const SizedBox(height: 6),
                  Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15.5, height: 1.3, fontWeight: FontWeight.w800, letterSpacing: -0.2)),
                  const SizedBox(height: 4),
                  Text(price > 0 ? (item.needsChoice ? 'from ${rupees(price)}' : rupees(price)) : 'Price on selection', style: const TextStyle(fontSize: 15, height: 1.4, fontWeight: FontWeight.w800)),
                  if (desc.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(desc, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, height: 1.4, color: muted)),
                  ],
                  if (!item.available && item.unavailableLabel != null)
                    Padding(padding: const EdgeInsets.only(top: 4), child: Text(item.unavailableLabel!, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Hp.bad))),
                ]),
              ),
            ),
            const SizedBox(width: 16),
            SizedBox(
              width: 112,
              height: 132,
              child: Stack(clipBehavior: Clip.none, children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: SizedBox(
                    width: 112,
                    height: 112,
                    child: ColoredBox(color: Hp.surface2(context), child: ItemPhoto(url: item.imageUrl, name: item.name)),
                  ),
                ),
                Positioned(bottom: 0, left: 8, right: 8, child: _AddControl(item: item, shop: shop, onAdd: onAdd)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// ADD, or the stepper once the dish is in the bag.
class _AddControl extends StatelessWidget {
  const _AddControl({required this.item, required this.shop, required this.onAdd});
  final MenuItem item;
  final Shop shop;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Cart.instance,
      builder: (context, _) {
        final q = Cart.instance.quantityOf(shop.id, item.id);
        final enabled = item.available;
        if (q == 0 || !enabled) {
          return InkWell(
            onTap: enabled ? onAdd : null,
            borderRadius: BorderRadius.circular(999),
            child: Container(
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: enabled && shop.canOrder ? Hp.accent.withValues(alpha: 0.35) : Hp.lineStrong(context), width: 1),
                boxShadow: const [BoxShadow(color: Color(0x2E000000), blurRadius: 10, offset: Offset(0, 3))],
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(enabled ? 'ADD' : 'N/A', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: enabled && shop.canOrder ? Hp.accentDeep : const Color(0xFF9189AC))),
                if (enabled && item.hasChoices) ...[const SizedBox(width: 2), Icon(Icons.add_rounded, size: 14, color: shop.canOrder ? Hp.accentDeep : const Color(0xFF9189AC))],
              ]),
            ),
          );
        }
        final lines = Cart.instance.cartFor(shop.id)?.lines.where((l) => l.itemId == item.id).toList() ?? const <CartLine>[];
        return Container(
          height: 36,
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Hp.accent, Hp.accentDeep]),
            borderRadius: BorderRadius.circular(999),
            boxShadow: const [BoxShadow(color: Hp.glow, blurRadius: 12, offset: Offset(0, 4))],
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            InkWell(
              onTap: lines.isEmpty ? null : () => Cart.instance.setQuantity(shop.id, lines.last, lines.last.quantity - 1),
              child: const SizedBox(width: 32, height: 36, child: Icon(Icons.remove_rounded, size: 18, color: Colors.white)),
            ),
            Text('$q', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14)),
            InkWell(onTap: onAdd, child: const SizedBox(width: 32, height: 36, child: Icon(Icons.add_rounded, size: 18, color: Colors.white))),
          ]),
        );
      },
    );
  }
}

/// Who the customer is buying from: the licences Hyperpik has checked, and the shop's tax registration.
class _Licences extends StatelessWidget {
  const _Licences({required this.menu});
  final ShopMenu menu;

  @override
  Widget build(BuildContext context) {
    final muted = Hp.muted(context);
    final faint = Hp.faint(context);
    final shop = menu.shop;
    Widget row(IconData icon, Color color, String title, String sub) => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(padding: const EdgeInsets.only(top: 1), child: Icon(icon, size: 18, color: color)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontSize: 14, height: 1.4, fontWeight: FontWeight.w600)),
                Text(sub, style: TextStyle(fontSize: 13, height: 1.4, color: muted)),
              ]),
            ),
          ]),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 28, 16, 0),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: cardDecoration(context),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [Icon(Icons.verified_user_outlined, size: 18, color: Hp.accent), SizedBox(width: 8), Text('Licences & registrations', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700))]),
          const SizedBox(height: 2),
          Text('Checked by Hyperpik before ${shop.name} could sell here.', style: TextStyle(fontSize: 13, height: 1.4, color: faint)),
          if (menu.licences.isEmpty && menu.gstin == null)
            Padding(padding: const EdgeInsets.only(top: 12), child: Text("This shop's licence details have not been added yet.", style: TextStyle(fontSize: 13, color: muted))),
          for (final l in menu.licences)
            row(Icons.verified_rounded, Hp.ok, l.label, l.validUntil == null ? 'Verified by Hyperpik' : 'Verified by Hyperpik · valid until ${DateFormat('d MMM yyyy').format(l.validUntil!)}'),
          if (menu.gstin != null) row(Icons.receipt_long_outlined, Hp.accent, 'GSTIN ${menu.gstin}', 'Tax registration of the seller'),
          if ((shop.addressLine ?? '').isNotEmpty) row(Icons.storefront_outlined, muted, shop.name, shop.addressLine!),
        ]),
      ),
    );
  }
}

/// The shop's running offers as a row of cards you swipe through, with a dot for each.
class _OffersCarousel extends StatefulWidget {
  const _OffersCarousel({required this.offers});
  final List<ShopOffer> offers;

  @override
  State<_OffersCarousel> createState() => _OffersCarouselState();
}

class _OffersCarouselState extends State<_OffersCarousel> {
  final _controller = PageController(viewportFraction: 0.86);
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final offers = widget.offers;
    return Column(children: [
      SizedBox(
        height: 76,
        child: PageView.builder(
          controller: _controller,
          itemCount: offers.length,
          onPageChanged: (i) => setState(() => _page = i),
          itemBuilder: (_, i) {
            final o = offers[i];
            final detail = o.code != null
                ? 'Use code ${o.code}'
                : o.minOrder > 0
                    ? 'On orders above ${rupees(o.minOrder)}'
                    : ((o.subtitle ?? '').isNotEmpty ? o.subtitle! : 'On selected items');
            return Padding(
              padding: EdgeInsets.only(left: i == 0 ? 16 : 4, right: 8),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  gradient: const LinearGradient(begin: Alignment.centerLeft, end: Alignment.centerRight, colors: [Color(0xFF3B1AA0), Color(0xFF1C1240)]),
                  border: Border.all(color: Hp.accentHi.withValues(alpha: 0.35), width: 0.8),
                ),
                child: Row(children: [
                  const Icon(Icons.local_offer_rounded, color: Color(0xFFC9B8FF), size: 26),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(o.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFFD9CCFF), fontWeight: FontWeight.w800, fontSize: 17, height: 1.2)),
                      const SizedBox(height: 2),
                      Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.8))),
                    ]),
                  ),
                ]),
              ),
            );
          },
        ),
      ),
      if (offers.length > 1)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < offers.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == _page ? 16 : 6,
                height: 5,
                decoration: BoxDecoration(color: i == _page ? Hp.accent : Hp.line(context), borderRadius: BorderRadius.circular(3)),
              ),
          ]),
        ),
    ]);
  }
}


/// Search this shop's products: every word has to appear in a product's name, description, pack size or brand.
class _ProductSearch extends StatelessWidget {
  const _ProductSearch({required this.controller, required this.onChanged});
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Search products in this shop',
        prefixIcon: const Icon(Icons.search_rounded, size: 20),
        suffixIcon: ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (_, v, __) => v.text.isEmpty
              ? const SizedBox.shrink()
              : IconButton(
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                ),
        ),
        isDense: true,
        filled: true,
        fillColor: Hp.surface(context),
        contentPadding: const EdgeInsets.symmetric(vertical: 13),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: Hp.line(context), width: 0.8)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: Hp.line(context), width: 0.8)),
      ),
    );
  }
}

/// "Book a table": shown only when the shop has switched bookings on.
class _BookTable extends StatelessWidget {
  const _BookTable({required this.shop});
  final Shop shop;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ReserveScreen(shop: shop))),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: cardDecoration(context),
        child: const Row(children: [
          Icon(Icons.event_seat_outlined, size: 20),
          SizedBox(width: 12),
          Expanded(child: Text('Book a table', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
          Icon(Icons.chevron_right_rounded),
        ]),
      ),
    );
  }
}
