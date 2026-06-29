# Table tests

Exercises GitHub-style tables: alignment, optional outer pipes, ragged rows,
inline formatting in cells, escaped pipes, wide tables, and prose-heavy cells
that must wrap to fit the reading column.

## Basic table

| Name | Role     |
| ---- | -------- |
| Ada  | Pioneer  |
| Alan | Theorist |

## Column alignment — left, centre, right

| Left       | Centre      | Right |
| :--------- | :---------: | ----: |
| start      | middle      | end   |
| a          | bb          | ccc   |

## Without outer pipes

Name   | Score
------ | ----:
Tea    | 9
Coffee | 11

## Ragged rows — too few and too many cells are normalised

| A        | B   | C     |
| -------- | --- | ----- |
| only one |
| one      | two |
| one      | two | three | four |

## Inline formatting and code inside cells

| Syntax       | Renders as                  |
| ------------ | --------------------------- |
| `**bold**`   | **bold**                    |
| `*italic*`   | *italic*                    |
| `` `code` `` | `code`                      |
| `[link]()`   | [a link](https://example.com) |

## Escaped pipes inside cells

| Expression    | Meaning            |
| ------------- | ------------------ |
| `a \| b`      | a OR b             |
| `x \| y \| z` | three alternatives |

## A wide numeric table — columns share the width

| One | Two | Three | Four | Five | Six | Seven | Eight | Nine | Ten |
| --- | --- | ----- | ---- | ---- | --- | ----- | ----- | ---- | --- |
| 1   | 2   | 3     | 4    | 5    | 6   | 7     | 8     | 9    | 10  |

## Prose-heavy cells must wrap, not clip — "Where Things Stand Today"

| Area              | Status                                                                                       | Notes                                                                                                  |
| ----------------- | -------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------ |
| Availability      | Fable 5 is paused while the team works through a backlog of safety and reliability evals.     | No firm public date yet; expect a staged rollout rather than a single switch-flip across all surfaces.  |
| Performance       | Early internal builds show meaningfully faster output at the same quality tier as before.     | Latency wins come from serving changes, not a smaller model — the capability bar is held constant.      |
| What to do now    | Keep using Opus 4.8 for anything latency-tolerant and high-stakes; it remains the default.    | Watch the changelog; when Fable returns it will be opt-in first so you can compare side by side.        |

## A single-column table

| Just one column |
| --------------- |
| Row one         |
| Row two         |

## A pipe in prose is not a table

This sentence contains a | pipe character but is followed by ordinary text,
so it must stay a plain paragraph.
