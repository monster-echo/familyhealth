import familyHealthTest, { familyHealthIntegrationTest } from './FamilyHealth.test';

export default function testsuite() {
  familyHealthTest();
  familyHealthIntegrationTest();
}
