import { Controller } from "@hotwired/stimulus"
import "trix"
import "@rails/actiontext"

// Tables are content attachments so Trix retains their structure on save/reopen.
export default class extends Controller {
  static targets = ["dialog", "grid", "header", "rows", "columns", "message", "linkText", "linkUrl"]

  get editor() { return this.element.querySelector("trix-editor").editor }

  open() {
    this.activeCell = null
    this.range = this.editor.getSelectedRange()
    const document = this.editor.getDocument()
    this.attachment = document.getAttachments().find(attachment => {
      const range = document.getRangeOfAttachment(attachment)
      return attachment.getContent()?.includes('class="article-table"') && range && this.range[0] >= range[0] && this.range[0] <= range[1]
    })
    const content = this.attachment?.getContent()
    const table = content ? new DOMParser().parseFromString(content, "text/html").querySelector("table") : null
    this.headerTarget.checked = table ? !!table.querySelector("th") : true
    this.draw(table ? this.readTable(table) : Array.from({ length: 3 }, () => Array(3).fill("")))
    this.dialogTarget.showModal()
    this.gridTarget.querySelector("textarea")?.focus()
  }

  close() { this.dialogTarget.close() }

  selectCell(event) {
    if (event.target.matches("textarea[data-row]")) this.activeCell = event.target
  }

  insertLink() {
    const cell = this.activeCell
    if (!cell || !cell.isConnected) {
      this.messageTarget.textContent = "リンクを入れるセルを先に選んでください。"
      return
    }
    const url = externalURL(this.linkUrlTarget.value.trim())
    if (!url) {
      this.messageTarget.textContent = "http:// または https:// で始まる正しいURLを入力してください。"
      return
    }
    const label = (this.linkTextTarget.value || cell.value.slice(cell.selectionStart, cell.selectionEnd) || url).replace(/\\/g, "\\\\").replace(/([\[\]])/g, "\\$1")
    cell.setRangeText(`[${label}](${url.replace(/\(/g, "%28").replace(/\)/g, "%29")})`, cell.selectionStart, cell.selectionEnd, "end")
    this.linkTextTarget.value = ""
    this.linkUrlTarget.value = ""
    this.messageTarget.textContent = ""
    cell.focus()
  }

  readTable(table) {
    if (table.querySelector("[rowspan]:not([rowspan='1']), [colspan]:not([colspan='1'])")) {
      throw new Error("結合セルには対応していません。Excelでセルの結合を解除してから貼り付けてください。")
    }
    return Array.from(table.rows, row => Array.from(row.cells, cell => {
      const copy = cell.cloneNode(true)
      copy.querySelectorAll("a[href]").forEach(link => {
        const url = externalURL(link.getAttribute("href"))
        if (url) link.replaceWith(`[${link.textContent.replace(/\\/g, "\\\\").replace(/([\[\]])/g, "\\$1")}](${url.replace(/\(/g, "%28").replace(/\)/g, "%29")})`)
      })
      copy.querySelectorAll("br").forEach(br => br.replaceWith("\n"))
      return copy.textContent
    }))
  }

  values() {
    return Array.from(this.gridTarget.querySelectorAll("tr"), row => Array.from(row.querySelectorAll("textarea"), input => input.value))
  }

  refreshHeader() { this.draw(this.values()) }

  draw(values) {
    const columns = Math.max(1, ...values.map(row => row.length))
    if (values.length > 100 || columns > 20) throw new Error("表は100行・20列以内にしてください。")
    this.messageTarget.textContent = ""
    const fragment = document.createDocumentFragment()
    values.forEach((row, rowIndex) => {
      const tr = document.createElement("tr")
      for (let column = 0; column < columns; column++) {
        const td = document.createElement(this.headerTarget.checked && rowIndex === 0 ? "th" : "td")
        const input = document.createElement("textarea")
        input.rows = 2
        input.value = row[column] || ""
        input.setAttribute("aria-label", `${rowIndex + 1}行${column + 1}列`)
        input.dataset.row = rowIndex
        input.dataset.column = column
        td.append(input)
        tr.append(td)
      }
      fragment.append(tr)
    })
    this.gridTarget.replaceChildren(fragment)
    this.rowsTarget.value = values.length
    this.columnsTarget.value = columns
  }

  resize() {
    const rows = Number(this.rowsTarget.value), columns = Number(this.columnsTarget.value)
    if (!Number.isInteger(rows) || rows < 1 || rows > 100 || !Number.isInteger(columns) || columns < 1 || columns > 20) {
      this.messageTarget.textContent = "行数は1〜100、列数は1〜20で指定してください。"
      return
    }
    const old = this.values()
    if ((rows < old.length || columns < old[0].length) && !window.confirm("はみ出すセルの内容を削除しますか？")) return
    this.draw(Array.from({ length: rows }, (_, r) => Array.from({ length: columns }, (_, c) => old[r]?.[c] || "")))
  }

  paste(event) {
    const html = event.clipboardData?.getData("text/html") || ""
    const text = event.clipboardData?.getData("text/plain") || ""
    const document = html ? new DOMParser().parseFromString(html, "text/html") : null
    const table = document?.querySelector("table")
    if (!table && !text.includes("\t")) return
    event.preventDefault()
    event.stopImmediatePropagation()
    try {
      if (table && event.target.closest("trix-editor") && this.pasteDocument(document)) return
      const incoming = table ? this.readTable(table) : parseTSV(text)
      if (event.target.closest("trix-editor")) {
        this.range = this.editor.getSelectedRange()
        this.attachment = null
        this.headerTarget.checked = true
        this.draw(incoming)
        this.dialogTarget.showModal()
      } else {
        const row = Number(event.target.dataset.row || 0), column = Number(event.target.dataset.column || 0)
        const old = this.values()
        const rows = Math.max(old.length, row + incoming.length)
        const columns = Math.max(old[0].length, column + Math.max(...incoming.map(r => r.length)))
        const merged = Array.from({ length: rows }, (_, r) => Array.from({ length: columns }, (_, c) => old[r]?.[c] || ""))
        incoming.forEach((cells, r) => cells.forEach((value, c) => { merged[row + r][column + c] = value }))
        this.draw(merged)
      }
    } catch (error) {
      if (!this.dialogTarget.open) {
        this.range = this.editor.getSelectedRange()
        this.attachment = null
        this.draw(Array.from({ length: 3 }, () => Array(3).fill("")))
        this.dialogTarget.showModal()
      }
      this.messageTarget.textContent = error.message
    }
  }

  pasteDocument(document) {
    const body = document.body
    body.querySelectorAll("script, style, meta, link").forEach(node => node.remove())
    const tables = Array.from(body.querySelectorAll("table"))
    const outside = body.cloneNode(true)
    outside.querySelectorAll("table").forEach(table => table.remove())
    if (tables.length === 1 && !outside.textContent.trim() && !outside.querySelector("img")) return false

    // Validate the complete clipboard before changing the article, including later tables.
    const contents = tables.map(table => {
      if (table.querySelector("table")) throw new Error("入れ子の表には対応していません。表を分けて貼り付けてください。")
      const rows = this.readTable(table)
      if (rows.length > 100 || rows.some(row => row.length > 20)) throw new Error("表は100行・20列以内にしてください。")
      return tableHTML(rows, !!table.querySelector("th"))
    })
    const range = document.createRange()
    range.setStart(body, 0)
    const parts = []
    const appendText = () => {
      const container = document.createElement("div")
      container.append(range.cloneContents())
      if (container.textContent.trim() || container.querySelector("img, br")) parts.push({ html: container.innerHTML })
    }
    tables.forEach((table, index) => {
      range.setEndBefore(table)
      appendText()
      parts.push({ content: contents[index] })
      range.setStartAfter(table)
    })
    range.setEnd(body, body.childNodes.length)
    appendText()
    this.editor.recordUndoEntry("文章と表の貼り付け")
    parts.forEach(part => {
      if (part.content) {
        this.editor.insertAttachment(new window.Trix.Attachment({ content: part.content, contentType: "text/html" }))
        this.editor.insertString("\n")
      } else this.editor.insertHTML(part.html)
    })
    return true
  }

  save() {
    const content = tableHTML(this.values(), this.headerTarget.checked)
    if (this.attachment) this.attachment.setAttributes({ content })
    else {
      this.editor.setSelectedRange(this.range)
      this.editor.insertAttachment(new window.Trix.Attachment({ content, contentType: "text/html" }))
      this.editor.insertString("\n")
    }
    this.close()
    this.element.querySelector("trix-editor").focus()
  }
}

export function tableHTML(rows, header) {
  return `<div class="article-table"><table><tbody>${rows.map((row, index) => `<tr>${row.map(value => { const tag = header && index === 0 ? "th" : "td"; return `<${tag}>${renderCell(value)}</${tag}>` }).join("")}</tr>`).join("")}</tbody></table></div>`
}

// Excel quotes multiline cells and embedded quotes in its plain-text format.
export function parseTSV(text) {
  const rows = [[]]
  let cell = "", quoted = false
  const input = text.replace(/\r\n/g, "\n").replace(/\r/g, "\n")
  for (let i = 0; i < input.length; i++) {
    const char = input[i]
    if (char === '"' && (quoted || cell === "")) {
      if (quoted && input[i + 1] === '"') { cell += '"'; i++ }
      else quoted = !quoted
    } else if (!quoted && (char === "\t" || char === "\n")) {
      rows[rows.length - 1].push(cell); cell = ""
      if (char === "\n") rows.push([])
    } else cell += char
  }
  rows[rows.length - 1].push(cell)
  if (input.endsWith("\n") && rows.at(-1).length === 1 && rows.at(-1)[0] === "") rows.pop()
  return rows
}

function externalURL(value) {
  if (!/^https?:\/\//i.test(value)) return null
  try {
    const url = new URL(value)
    return ["http:", "https:"].includes(url.protocol) ? url.href : null
  } catch { return null }
}

const escape = value => String(value).replace(/[&<>"']/g, char => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[char])).replace(/\r?\n/g, "<br>")

export function renderCell(value) {
  const source = String(value)
  const pattern = /\[((?:\\.|[^\]\n])*)\]\((https?:\/\/[^\s<>)]*)\)|https?:\/\/[^\s<>]+/gi
  let result = "", position = 0
  for (const match of source.matchAll(pattern)) {
    result += escape(source.slice(position, match.index))
    const url = externalURL(match[2] || match[0])
    const label = match[1] === undefined ? match[0] : match[1].replace(/\\(.)/g, "$1")
    result += url ? `<a href="${escape(url)}" target="_blank" rel="noopener noreferrer">${escape(label)}</a>` : escape(match[0])
    position = match.index + match[0].length
  }
  return result + escape(source.slice(position))
}
