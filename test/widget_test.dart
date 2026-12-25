import 'package:bot_hosting_app/models.dart';
import 'package:bot_hosting_app/payment.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('redirect classification', () {
    expect(classifyRedirect('https://gw.example/pay/success'),
        PaymentRedirect.success);
    expect(classifyRedirect('https://gw.example/pay/failed'),
        PaymentRedirect.failed);
    expect(classifyRedirect('https://gw.example/pay/cancel'),
        PaymentRedirect.cancelled);
    expect(classifyRedirect('https://gw.example/checkout/123'),
        PaymentRedirect.unknown);
  });

  test('order final states', () {
    expect(const OrderInfo(id: '1', status: 'paid').isFinal, isTrue);
    expect(const OrderInfo(id: '1', status: 'pending').isFinal, isFalse);
  });

  test('plan prices are display data with server-side ids', () {
    expect(HostingPlan.all.map((p) => p.id),
        containsAll(['starter', 'pro', 'plus']));
  });
}
