import 'package:flutter/material.dart';

import 'package:cached_network_image/cached_network_image.dart';

import '../../core/api.dart';
import '../../core/media.dart';
import '../../core/nav.dart';
import '../../core/models.dart';
import '../../core/place.dart';
import '../../core/site_chrome.dart';
import '../../core/theme.dart';

/// The Categories tab: every category as a tile, with a search box to narrow them.
class CategoriesTab extends StatefulWidget {
  const CategoriesTab({super.key});

  @override
  State<CategoriesTab> createState() => _CategoriesTabState();
}

class _CategoriesTabState extends State<CategoriesTab> {
  List<Category>? _categories;
  Map<String, int> _counts = {};
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final p = Place.instance;
      final d = await Api.home(lat: p.isCurrent ? p.lat : null, lng: p.isCurrent ? p.lng : null);
      final counts = <String, int>{};
      for (final s in d.shops) {
        counts[s.category] = (counts[s.category] ?? 0) + 1;
      }
      if (mounted) {
        setState(() {
          _categories = d.catalog.isNotEmpty ? d.catalog : d.categories;
          _counts = counts;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = _categories;
    final muted = Hp.muted(context);
    return SitePage(
      onRefresh: _load,
      bottom: 110,
      children: [
        const PageHeading(label: 'Browse', title: 'All categories'),
        if (_error != null)
          Padding(padding: const EdgeInsets.all(24), child: Column(children: [Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: muted)), const SizedBox(height: 14), FilledButton(onPressed: _load, child: const Text('Try again'))]))
        else if (all == null)
          const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))
        else
          GridView.builder(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: all.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, mainAxisSpacing: 18, crossAxisSpacing: 8, mainAxisExtent: 128),
            itemBuilder: (_, i) => _CategoryCircle(category: all[i], count: all[i].shops > 0 ? all[i].shops : (_counts[all[i].label] ?? 0)),
          ),
      ],
    );
  }
}


/// A category as on the home screen: a round photo in a thin ring, its name, and how many shops have it. A tap shows its
/// shops on Home, as before.
class _CategoryCircle extends StatelessWidget {
  const _CategoryCircle({required this.category, required this.count});
  final Category category;
  final int count;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () {
        Navigator.of(context).popUntil((r) => r.isFirst);
        shellTab.value = tabHome;
        homeCategory.value = category.key;
      },
      child: Column(children: [
        Container(
          width: 70,
          height: 70,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(shape: BoxShape.circle, color: Hp.line(context)),
          child: Container(
            decoration: BoxDecoration(shape: BoxShape.circle, color: Hp.surface2(context), border: Border.all(color: Hp.page(context), width: 2)),
            clipBehavior: Clip.antiAlias,
            child: Media.tileAsset(category.key) != null
                ? Image.asset(Media.tileAsset(category.key)!, fit: BoxFit.cover, cacheWidth: 200, gaplessPlayback: true)
                : CachedNetworkImage(
                    imageUrl: Media.category(category.key),
                    fit: BoxFit.cover,
                    memCacheWidth: 200,
                    fadeInDuration: const Duration(milliseconds: 200),
                    errorWidget: (_, __, ___) => Center(child: Text(category.icon ?? '🛍️', style: const TextStyle(fontSize: 26))),
                    placeholder: (_, __) => const SizedBox.shrink(),
                  ),
          ),
        ),
        const SizedBox(height: 7),
        Text(category.label, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, height: 1.2, fontWeight: FontWeight.w700)),
        if (count > 0) ...[
          const SizedBox(height: 2),
          Text('$count ${count == 1 ? 'shop' : 'shops'}', style: TextStyle(fontSize: 11, height: 1.2, color: Hp.faint(context))),
        ],
      ]),
    );
  }
}
