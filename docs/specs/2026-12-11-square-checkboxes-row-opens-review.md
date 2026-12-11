# Square checkboxes; a row click opens Review

## Decisions

- Every checkbox in the app is square, never round.
- Only a click on the checkbox selects an item. A click on the item itself opens its Review.
- Both rules apply everywhere in the app.

## Inferred, not decided

- Space on a focused row still ticks; Return opens, as a click does.
- A row with nothing to open (a file inside Review, a folder inside a project's window) does nothing on click.
- A control that is only a checkbox and its label (select all, a modal's tick-all) takes the click on the label.
- Radio marks stay round: the welcome page's look picker and the Duplicates Keep radio.

## Status

Done on `feat/square-ticks`. A read-only review ran and its keyboard, VoiceOver and locked-box findings are fixed. Clicks in the running app were not driven.
