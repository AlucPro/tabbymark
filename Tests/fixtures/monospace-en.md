# The Monospace Web

## Introduction

Monospace fonts are dear to many of us. Some find them more readable, consistent, and beautiful, than their proportional alternatives. Maybe we're just brainwashed from spending years in terminals?

On this page, I use a [monospace grid](https://owickstrom.github.io/the-monospace-web/) to align text and draw diagrams. Standard elements should _just work,_ at least that's the goal. It's semantic HTML, rendered as if we were back in the 70s.

Look at this horizontal break:

---

Lovely. Strong text is **emphasized** in the same rhythm.

## Lists

This is a plain old bulleted list:

- Banana
- Paper boat
- Cucumber
- Rocket

Ordered lists look pretty much as you'd expect:

1. Goals
2. Motivations
   1. Intrinsic
   2. Extrinsic
3. Second-order effects

## Tables

We can use regular tables that automatically adjust to the monospace grid. They're responsive.

| Name | Dimensions | Position |
| --- | --- | --- |
| Boboli Obelisk | 1.41m × 1.41m × 4.87m | 43°45'50.78"N 11°15'3.34"E |
| Pyramid of Khafre | 215.25m × 215.25m × 136.4m | 29°58'34"N 31°07'51"E |

## ASCII Drawings

```
╭─────────────────╮
│ MONOSPACE ROCKS │
╰─────────────────╯
```

```
 1  │   █         ░         ░          ░
 0  └───▀─────────▀─────────▀──────────▀─────────────
      Socks     Jeans     Shirts   USB Drives
```

A deliberately long line to check horizontal scrolling without changing its spaces:

```
0123456789 0123456789 0123456789 0123456789 0123456789 0123456789 0123456789 0123456789 0123456789 0123456789
```

## Code

~~~js
// 每天留一点时间，记下路上的风景
const minutes = 15
function note(place) {
  return `<em>${place}</em> · ${minutes} 分钟`
}
~~~

## Media

![A room in an old French castle](./图%20片.png)

The paragraph after the image returns to the text grid.
