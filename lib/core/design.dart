import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../features/shop/shop_screen.dart';
import 'item_photo.dart';
import 'models.dart';
import 'theme.dart';
import 'widgets.dart';

/// The pieces of the customer app's look, first drawn for the home screen (1.7.7) and now shared by every screen: a section
/// heading with a grey line under it, the photo-first shop card, the pill tabs, and the little plates that sit on photos.
/// One place, so the home, a category, favourites and search all show a shop the same way.

/// How the website words a shop's delivery on its card.
String deliveryText(Shop s) {
  if (s.deliveryMode == 'self') return s.baseDeliveryFee == 0 ? 'FREE delivery' : '₹${s.baseDeliveryFee.toStringAsFixed(0)} delivery';
  return 'Delivery fee at checkout';
}

String distanceText(double km) => km < 1 ? '${(km * 1000).round().clamp(100, 999)} m' : '${km.toStringAsFixed(1)} km';

/// "Popular near you": a row of tabs (All and each category) over a row of shop cards, best rated first.
/// A section's heading as the website prints it: the title, and a "See all" link at the right.
class SectionHead extends StatelessWidget {
  const SectionHead({super.key, required this.title, this.subtitle, this.onSeeAll});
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
const kGreyscale = ColorFilter.matrix(<double>[
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0,
  0.2126, 0.7152, 0.0722, 0, 0,
  0, 0, 0, 1, 0,
]);

/// A shop's logo in the little plate that overlaps the foot of its photo.
class ShopLogo extends StatelessWidget {
  const ShopLogo({super.key, required this.shop, required this.size, this.circle = false});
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
              memCacheWidth: (size * 3).round(),
              fadeInDuration: const Duration(milliseconds: 200),
              errorWidget: (_, __, ___) => const Icon(Icons.storefront, color: Hp.accent),
            ),
    );
  }
}

/// "Closed" / "Too far" over a shop's photo.
class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.label, required this.fontSize, required this.vertical, required this.horizontal, required this.alpha, required this.weight});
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

class PillTab extends StatelessWidget {
  const PillTab({super.key, required this.label, required this.on, required this.onTap});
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

void openShop(BuildContext context, Shop shop) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ShopScreen(handle: shop.handle, preview: shop)));

/// A shop's photo with what sits on it: rating, heart, offer, and Closed / Too far.
class ShopPhoto extends StatelessWidget {
  const ShopPhoto({super.key, required this.shop, required this.height});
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
              colorFilter: dim ? kGreyscale : const ColorFilter.mode(Colors.transparent, BlendMode.dst),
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
                child: StatusPill(label: closed ? 'Closed now' : 'Too far to deliver', fontSize: 12, vertical: 4, horizontal: 10, alpha: 0.9, weight: FontWeight.w700),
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
class ShopMeta extends StatelessWidget {
  const ShopMeta({super.key, required this.shop});
  final Shop shop;

  @override
  Widget build(BuildContext context) {
    final faint = Hp.faint(context);
    final free = shop.deliveryMode == 'self' ? shop.baseDeliveryFee == 0 : false;
    final delivery = shop.freeDeliveryOver != null && shop.deliveryMode != 'self' ? 'Free over ${rupees(shop.freeDeliveryOver!)}' : deliveryText(shop);
    final style = TextStyle(fontSize: 12.5, height: 1.3, color: faint, fontWeight: FontWeight.w600);
    return Row(
      children: [
        Icon(Icons.schedule_rounded, size: 14, color: faint),
        const SizedBox(width: 4),
        Text(shop.prepMinutes > 0 ? '${shop.prepMinutes}–${shop.prepMinutes + 10} min' : 'Quick', style: style),
        if (shop.distanceKm != null) ...[
          Text('  ·  ', style: style),
          Text(distanceText(shop.distanceKm!), style: style),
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
class ShopTile extends StatelessWidget {
  const ShopTile({super.key, required this.shop, required this.photoHeight});
  final Shop shop;
  final double photoHeight;

  @override
  Widget build(BuildContext context) {
    final tags = shop.displayTags.take(3).join(' · ');
    final sub = tags.isNotEmpty ? tags : ((shop.subtitle ?? '').isNotEmpty ? shop.subtitle! : shop.category);
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => openShop(context, shop),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ShopPhoto(shop: shop, height: photoHeight),
          const SizedBox(height: 10),
          Row(
            children: [
              ShopLogo(shop: shop, size: 34, circle: true),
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
          ShopMeta(shop: shop),
        ],
      ),
    );
  }
}
