import interfaceParityTest from './InterfaceParity.test';
import cloudParityTest from './CloudParity.test';
import localUnitTest from './LocalUnit.test';

export default function testsuite() {
  localUnitTest();
  cloudParityTest();
  interfaceParityTest();
}
