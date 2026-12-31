"""2 prose-lint rules cost time in line with the text they read, and find what they found before.

Regressions it catches: the code-span mask retried every split of a long backtick run and took over a minute on 1
line, and the number-word rule rescanned the text before each number word, so a long paragraph cost the square of
its length. The expected number-word findings were taken from the rule before it stopped rescanning, so a change in
cost that changes a result fails here.
"""
import sys
import time
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from lint_support import load_lint  # noqa: E402

LINT = load_lint()
SENTENCES = {
    "We found a couple of bugs.": "'a couple of': write 2",
    "That leaves a couple of.": "",
    "The job runs at seven pm.": "",
    "We meet at three.": "",
    "It returned 5 two times.": "",
    "Two thirds of the hosts answered.": "",
    "We met the Seven Dwarfs team.": "",
    "This ships on Day Two.": "'Two': write 2",
    "Three tenants read the list.": "'Three': write 3",
    "(See the log.) Four hosts failed.": "'Four': write 4",
    "We filed twenty-one tickets.": "'twenty-one': write 21",
    "It sent two hundred requests.": "'two hundred': write 200",
    "It probed a dozen hosts.": "'a dozen': write 12",
    "One of the fields is empty.": "",
    "No one outside the tenant can read it.": "",
    "We filed one finding.": "'one': write 1",
    "We keep one inbox.": "",
    "We kept one name and fixed 2 bugs.": "'one': write 1",
    "We filed one new ticket.": "'one': write 1",
    "If one goes down, the rest stay up.": "",
    "The page broke at one point today.": "",
    "The tenant's one admin left.": "",
    "The tenant's one finding left.": "",
    "Another tenant filed one finding.": "'one': write 1",
    "The only one tenant left.": "",
    "One host failed and another passed.": "",
    "We allow one request per minute.": "",
    "Three tenants share one inbox.": "'Three': write 3, 'one': write 1",
    "We keep one inbox. It holds 4 threads.": "",
    "It holds 4 threads. We keep one inbox.": "",
    "We keep one inbox; it holds 4 threads.": "",
    "The third step failed.": "",
    "It was a one-off run.": "",
    "The call starts at ten o'clock.": "",
    'The flag "seven" stays.': "",
    "Run `three` now.": "",
    "The scan stopped at nine and resumed.": "",
    "Pick one the team likes.": "",
    "They merged it into one list.": "",
    "We need one.": "",
    "One finding and one more ticket remain.": "'One': write 1",
    "Two tenants, the other one idle, failed.": "'Two': write 2",
}
TEMPLATES = ("One of the fields holds the name.", "The service writes each request to the audit log.",
             "No one outside the tenant reads it.", "The parser keeps the header as sent.",
             "Each reply carries the same status code.")


def number_words(text: str) -> list:
    found = LINT.rule_number_word(LINT.parse(text, True), {"number-word"})
    return [p.message[:-len(". " + LINT.NUMBER_SCOPE)] for p in found]


def seconds(doc) -> float:
    start = time.perf_counter()
    list(LINT.rule_number_word(doc, {"number-word"}))
    return time.perf_counter() - start


class CodeSpanMask(unittest.TestCase):
    def test_ordinary_code_spans_mask_as_before(self):
        cases = {
            "Run `make check` first.": "Run @ first.",
            "The span `` a`b `` holds a backtick.": "The span @ holds a backtick.",
            "Use `one` and `two` here.": "Use @ and @ here.",
            "An unclosed ` backtick stays.": "An unclosed ` backtick stays.",
            "(`paren`), `comma`, and `x`!": "(@), @, and @!",
            "": "",
            "```python": "```python",
            "``double`` and `single`": "@ and @",
        }
        for raw, want in cases.items():
            with self.subTest(raw):
                self.assertEqual(LINT.mask(raw).replace(LINT.MASK, "@"), want)

    def test_a_span_opens_and_closes_only_on_whole_backtick_runs(self):
        self.assertEqual(LINT.mask("`a``b`").replace(LINT.MASK, "@"), "@")
        self.assertEqual(LINT.mask("``a`"), "``a`")

    def test_a_long_run_of_backticks_masks_in_linear_time(self):
        line = "x" + "`" * 3200 + "y"
        start = time.perf_counter()
        masked = LINT.mask(line)
        self.assertLess(time.perf_counter() - start, 0.5)
        self.assertEqual(masked, line)


class NumberWordCost(unittest.TestCase):
    def test_each_branch_finds_what_it_found_before_the_rule_went_linear(self):
        for sentence, want in SENTENCES.items():
            with self.subTest(sentence):
                self.assertEqual(number_words(sentence + "\n"), [want] if want else [])
        self.assertEqual(number_words(" ".join(SENTENCES) + "\n"),
                         ["'a couple of': write 2, 'Two': write 2, 'Three': write 3, 'Four': write 4, "
                          "'twenty-one': write 21, 'two hundred': write 200, 'a dozen': write 12, 'Three': write 3, "
                          "'Two': write 2"])

    def test_a_paragraph_4_times_as_long_costs_under_8_times_as_much(self):
        small, large = (LINT.parse(" ".join(TEMPLATES[i % 5] for i in range(n)) + "\n", True) for n in (400, 1600))
        ratio = min(seconds(large) for _ in range(5)) / min(seconds(small) for _ in range(5))
        self.assertLess(ratio, 8)


if __name__ == "__main__":
    unittest.main()
