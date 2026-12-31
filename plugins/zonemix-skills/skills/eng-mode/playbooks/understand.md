# Understand

For how something works, why it is shaped that way, what a change does, or where recent work
stands. Read only: no code changes, no PR.

1. Say what you take the question to be, in 1 line. Explore on that reading and let the user
   redirect.
2. Pick the kind of answer:
   - **How it works.** Trace 1 real request or event from entry to effect, then name the parts,
     who owns each piece of state, and where each part lives. For a wide area, give the reading to
     a read-only agent and keep only its explanation.
   - **Why it is this way.** Answer from the record: the commits, PRs, ADRs and tickets that made
     it and each later change. Quote what the authors wrote, mark your own inference, and say what
     the record doesn't answer.
   - **What a change does.** Show the before and after of the behavior first, then the code.
   - **Where things stand.** Read `.agents/SESSION.md`, the ledger, recent branches and PRs, and
     past sessions on the topic. Check each against live state before you repeat it. Give every
     thread 1 state: merged, open PR, in flight, checked but not committed, reverted or planned.
   - **Catch me up on this chat.** What changed since their last message, in plain words, then each
     thing waiting on them with your pick.
3. Cite `file:line`, a commit or a page for each claim that matters.
4. When the question was really a decision, end with a recommendation and the reason. If the
   premise is wrong, say so first.

Someone who wants to be taught or quizzed gets `zonemix-skills:socratic-tutor`.

**Reply:** the answer in 1 paragraph, then the detail, then what you could not confirm.
