import unittest
import datetime as dt
from toptek_upstream_check import evaluate

class PolicyTests(unittest.TestCase):
    def test_policy(self):
        now=dt.datetime(2026,12,17,tzinfo=dt.timezone.utc)
        def rel(tag, date='2026-12-01', pre=False, draft=False):
            return dict(tag_name=tag,published_at=date+'T00:00:00Z',prerelease=pre,draft=draft)
        base=(1,5,3)
        a=rel('1.5.4')
        b=rel('1.5.5')
        self.assertFalse(evaluate([a],base,now)['eligible'])
        self.assertTrue(evaluate([a,b],base,now)['eligible'])
        self.assertFalse(evaluate([a,rel('1.5.5','2026-12-15')],base,now)['eligible'])
        self.assertFalse(evaluate([a,rel('1.5.5',pre=True),rel('1.5.6',draft=True),rel('nightly')],base,now)['eligible'])
        self.assertFalse(evaluate([a,a],base,now)['eligible'])

if __name__ == '__main__':
    unittest.main()
