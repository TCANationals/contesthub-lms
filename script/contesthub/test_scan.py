"""Exercise the redacted gate without Docker or secret-bearing reports."""

from contextlib import redirect_stdout
from io import StringIO
import json
from pathlib import Path
import runpy
import tempfile
import unittest


HERE = Path(__file__).resolve().parent
report_secrets = runpy.run_path(str(HERE / 'scan'))['report_secrets']


class SecretReviews(unittest.TestCase):
    def report(self, mode, source, *findings):
        log = StringIO()
        with redirect_stdout(log):
            blocked = report_secrets(mode, source, findings, 100)
        self.assertNotIn('sensitive-canary', log.getvalue())
        summary = json.loads(log.getvalue().splitlines()[-1])
        self.assertEqual(blocked, bool(summary['secrets']))
        return summary['secrets'], summary['reviewed']

    def test_changed_file_and_extra_occurrence_block(self):
        # Public browser site ID, not a server key. Keep the original bytes
        # out of test output even if a source change requires fresh review.
        path = 'public/500.html'
        finding = dict(File='/input/' + path, StartLine=83, RuleID='generic-api-key',
                       Match='sensitive-canary', Secret='sensitive-canary')
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory).resolve()
            target = source / path
            target.parent.mkdir()
            target.write_bytes((HERE.parents[1] / path).read_bytes())
            self.assertEqual(self.report('dir', source, finding, finding), (1, 1))
            with target.open('ab') as stream:
                stream.write(b'\n')
            self.assertEqual(self.report('dir', source, finding), (1, 0))

    def test_tree_approval_does_not_cover_a_new_commit(self):
        finding = dict(File='public/500.html', Commit='a' * 40, StartLine=83,
                       RuleID='generic-api-key', Match='sensitive-canary', Secret='sensitive-canary')
        self.assertEqual(self.report('git', None, finding), (1, 0))


if __name__ == '__main__':
    unittest.main()
