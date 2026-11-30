import 'package:flutter_test/flutter_test.dart';
import 'package:knight_shift/shared/models/subscription_model.dart';

CompanySubscription _sub(String status, String tier) => CompanySubscription(
      companyId: 'c',
      status: status,
      tier: tier,
      trialEnd: DateTime.now().add(const Duration(days: 10)),
    );

void main() {
  test('plan limits follow team size', () {
    expect(_sub('active', 'starter').peopleLimit, 10);
    expect(_sub('active', 'professional').peopleLimit, 30);
    expect(_sub('active', 'enterprise').peopleLimit, 75);
    expect(_sub('trialing', 'starter').peopleLimit, 75);
    expect(_sub('active', 'professional').planName, 'Team');
  });

  test('smallest plan that fits a team', () {
    expect(CompanySubscription.planForTeamSize(4), 'starter');
    expect(CompanySubscription.planForTeamSize(10), 'starter');
    expect(CompanySubscription.planForTeamSize(11), 'professional');
    expect(CompanySubscription.planForTeamSize(75), 'enterprise');
    expect(CompanySubscription.planForTeamSize(76), isNull);
  });
}
