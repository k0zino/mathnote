import { memo } from 'react'
import ReactMarkdown from 'react-markdown'
import remarkGfm from 'remark-gfm'
import remarkMath from 'remark-math'
import rehypeKatex from 'rehype-katex'
import 'katex/dist/katex.min.css'
import { normalizeLatexDelimiters } from '../latex'

// A reference sits inside a button, so keep only phrasing content there.
const blocks = [
  'p', 'blockquote', 'pre', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'hr', 'br',
  'ol', 'ul', 'li', 'input', 'table', 'thead', 'tbody', 'tr', 'th', 'td', 'section',
]

// A draft edit or a delta in the next answer should not typeset the history.
export default memo(function Markdown({ children, excerpt }: { children: string; excerpt?: boolean }) {
  const Container = excerpt ? 'small' : 'div'
  const text = excerpt ? children.trimStart().slice(0, 512).split(/\r?\n\s*\r?\n/, 1)[0] : children
  return (
    <Container className={excerpt ? 'reference-excerpt' : 'markdown'}>
      <ReactMarkdown
        disallowedElements={excerpt ? blocks : undefined}
        unwrapDisallowed={excerpt}
        components={{
          // A generated answer must never initiate a request to a third party.
          img: ({ alt }) => <span>{alt || '图片'}</span>,
          a: ({ href, children }) => <span title={href}>{children}</span>,
        }}
        remarkPlugins={[remarkGfm, remarkMath]}
        rehypePlugins={[[rehypeKatex, { throwOnError: false, strict: false }]]}
      >
        {normalizeLatexDelimiters(text)}
      </ReactMarkdown>
    </Container>
  )
})
