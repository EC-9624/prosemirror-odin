import { Schema } from "prosemirror-model";

export const schema = new Schema({
  nodes: {
    doc: { content: "block+" },
    paragraph: {
      group: "block",
      content: "inline*",
      toDOM: () => ["p", 0],
      parseDOM: [{ tag: "p" }],
    },
    heading: {
      group: "block",
      content: "inline*",
      defining: true,
      attrs: { level: { default: 1, validate: "number" } },
      toDOM: (node) => ["h" + node.attrs.level, 0],
      parseDOM: [1, 2, 3, 4, 5, 6].map((level) => ({ tag: "h" + level, attrs: { level } })),
    },
    blockquote: {
      group: "block",
      content: "block+",
      defining: true,
      toDOM: () => ["blockquote", 0],
      parseDOM: [{ tag: "blockquote" }],
    },
    horizontal_rule: { group: "block" },
    code_block: { group: "block", content: "text*", marks: "", defining: true, code: true },
    ordered_list: { group: "block", content: "list_item+", attrs: { order: { default: 1 } } },
    bullet_list: {
      group: "block",
      content: "list_item+",
      toDOM: () => ["ul", 0],
      parseDOM: [{ tag: "ul" }],
    },
    list_item: {
      content: "paragraph block*",
      defining: true,
      toDOM: () => ["li", 0],
      parseDOM: [{ tag: "li" }],
    },
    text: { group: "inline" },
    hard_break: { group: "inline", inline: true, selectable: false },
    image: {
      group: "inline",
      inline: true,
      attrs: { src: {}, alt: { default: null }, title: { default: null } },
    },
  },
  marks: {
    link: {
      attrs: { href: {}, title: { default: null } },
      inclusive: false,
      toDOM: (mark) => ["a", mark.attrs, 0],
      parseDOM: [
        {
          tag: "a[href]",
          getAttrs: (el) => ({ href: el.getAttribute("href"), title: el.getAttribute("title") }),
        },
      ],
    },
    em: { toDOM: () => ["em", 0], parseDOM: [{ tag: "em" }] },
    strong: { toDOM: () => ["strong", 0], parseDOM: [{ tag: "strong" }] },
    code: { code: true },
  },
});
