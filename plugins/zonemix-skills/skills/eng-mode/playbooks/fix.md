# Fix

For anything broken, failing, flaky or wrong. Every line you ship traces to something you saw. A
change that "might help" is a guess and gets reverted.

1. **Get 1 command that goes red on this bug.** It drives the real path and checks the user's
   exact symptom, in seconds, with nobody at the keyboard. Try, in order: a failing test, a
   request or CLI call against the running program, a scripted browser, a replayed capture, a
   small harness around 1 part, random inputs, a bisect between a good and a bad version, and the
   same input through 2 versions. Read no code for a theory until this command exists.
2. **Raise the rate of a flaky one** until you can work with it: loop it, add load, narrow the
   timing window, fix the clock and the seed. If you can't get a red at all, stop and say what
   you tried and what access or capture would change that.
3. **Shrink it.** Cut inputs, steps and config 1 at a time while it stays red. What is left is the
   regression test.
4. **Write 3 to 5 causes, ranked,** unless the red command already shows the cause. Beside each,
   write what you would see if it were true. Test the one that splits the field best, and change
   1 thing at a time. Tag temporary logging with 1 unique prefix so a single search removes it.
5. **When 2 fixes on 1 assumption have failed,** write the assumption down and test it before a
   third.
6. **Fix the cause.** Ask whether the state that broke things is legitimate. If it is, handle it
   where the code went wrong. If it should never exist, find what made it. A retry, a clamp or a
   swallowed error usually hides the bug.
7. **Find its siblings.** Search for the same fault elsewhere and fix each. If this mistake was
   made before, or did harm, it becomes a check in this change
   ([references/determinism.md](../references/determinism.md)).
8. **Prove it.** The regression test failed before the fix and passes after, and the first command
   is green on the original case. When the fixed code keeps an invariant, make it a property test
   with the shrunk input committed ([tests.md](tests.md)).
9. **Clean up** the logging and scratch files. Commit the failing test before the fix, and put the
   cause in the commit message.

Redact secrets from every command and capture you show. With no place where a test can reach the
bug, say so: that is a design finding for [clean-up.md](clean-up.md).

**Reply:** what was broken, the cause, the fix, and the red then green output.
