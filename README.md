# Out & About list (tv-events)

`events.json` is the weekly family things-to-do list that the Telly TV app shows on its
Out & About calendar (today plus the next 30 days). It is researched and refreshed once a week.
The TV only reads this file (a few times a day at most). Everything in it is shown as plain text.

Fields per event: `t` title, `k` kind, `start`/`end` (YYYY-MM-DD), optional `repeat` (`sat`/`sun`),
`when`, `place`, `drive` (typical minutes by car), `cost`, `free`, `who` (`kid`, `teen` or `both`),
`why`, `src` (where it was checked), optional `star` (top pick) and `rain` (fine in wet weather).
