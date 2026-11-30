import 'package:flutter_test/flutter_test.dart';

import 'package:knight_shift/core/services/employee_service.dart';
import 'package:knight_shift/core/utils/friendly_error.dart';

void main() {
  group('EmployeeService.nameFromProfile', () {
    test('uses the full name when there is one', () {
      expect(
        EmployeeService.nameFromProfile(
            {'full_name': ' Pat Lee ', 'email': 'pat@b.com'}),
        'Pat Lee',
      );
    });

    test('falls back to the email when the name is blank', () {
      expect(
        EmployeeService.nameFromProfile({'full_name': '', 'email': 'pat@b.com'}),
        'pat@b.com',
      );
    });

    test('never returns a blank', () {
      expect(EmployeeService.nameFromProfile({}), 'Unnamed employee');
    });
  });

  test('friendlyError hides the "Exception:" prefix', () {
    expect(friendlyError(Exception('Shift too long')), 'Shift too long');
  });
}
