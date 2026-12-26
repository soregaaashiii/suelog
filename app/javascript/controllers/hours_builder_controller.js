import { Controller } from "@hotwired/stimulus"

const HOURS_FIELDS = [
  "[data-hours-regular]", "[data-hours-open]", "[data-hours-start1]", "[data-hours-end1]",
  "[data-hours-start2]", "[data-hours-end2]", "[data-smoking-nonsmoking]",
  "[data-smoking-same]", "[data-smoking-start]", "[data-smoking-end]"
]
const HOURS_METADATA = ["lastOrder1", "lastOrder2", "extraSmokingRanges", "smokingHoursUnknown"]

export default class extends Controller {
  connect() {
    this.updatePasteButtons()
    this.events?.abort()
    this.events = new AbortController()

    this.openingText =
      this.element.querySelector("#shop_opening_hours_text") ||
      this.element.querySelector("#shop_edit_request_proposed_opening_hours_text")

    this.holidayText =
      this.element.querySelector("#shop_holiday_hours_text") ||
      this.element.querySelector("#shop_edit_request_proposed_holiday_hours_text")

    this.closedText =
      this.element.querySelector("#shop_closed_days_text") ||
      this.element.querySelector("#shop_edit_request_proposed_closed_days_text")

    this.smokingText = this.element.querySelector("#shop_smoking_hours_text")

    this.bindEvents()
    this.applyExistingTextToUi()
  }

  disconnect() {
    this.events?.abort()
  }

  bindEvents() {
    this.element.querySelectorAll("input, select").forEach((input) => {
      input.addEventListener("change", () => {
        const row = input.closest("[data-hours-row]")
        if (row) {
          const unavailable = row.querySelector("[data-smoking-nonsmoking]")
          const same = row.querySelector("[data-smoking-same]")
          if (input === unavailable && unavailable.checked && same) same.checked = false
          if (input.matches("[data-smoking-start], [data-smoking-end]") && same) same.checked = false
          if ((input === same && same.checked) || input.matches("[data-smoking-start], [data-smoking-end]")) {
            if (unavailable) unavailable.checked = false
          }
        }
        this.rebuild()
      }, { signal: this.events.signal })
    })

    this.element.querySelectorAll("[data-copy-hours-to-all]").forEach((button) => {
      button.addEventListener("click", (event) => {
        event.preventDefault()
        this.copyHoursToAll(button.closest("[data-hours-row]"))
      }, { signal: this.events.signal })
    })
  }

  rangeText(start, end) {
    if (!start || !end) return ""
    return `${start}-${end}`
  }

  parseRange(text) {
    const match = text.match(/(\d{1,2}:\d{2})\s*[-〜~－–—]\s*(\d{1,2}:\d{2})/)
    if (!match) return ["", ""]
    return [match[1], match[2]]
  }

  setSelect(row, selector, value) {
    const select = row.querySelector(selector)
    if (!select || !value) return

    // 通常の手入力は15分刻みの選択肢を維持する。
    // 食べログから22:10など刻み外の時刻が来た場合は、その値だけを
    // 選択肢へ追加して空欄にせず、そのまま保存できるようにする。
    if (!Array.from(select.options).some((option) => option.value === value)) {
      select.add(new Option(value, value))
    }

    select.value = value
  }

  applyExistingTextToUi() {
    const opening = this.openingText?.value || ""
    const holiday = this.holidayText?.value || ""
    const closed = this.closedText?.value || ""

    this.applyClosedDays(closed)
    this.applyOpeningLines(opening)
    this.applyHolidayLine(holiday)
    opening.split(/\r?\n|\//).forEach(line => {
      const label = line.match(/^(祝日|祝前|祝後)\s+通常の曜日と同じ/)?.[1]
      if (!label) return
      const row = Array.from(this.element.querySelectorAll("[data-hours-row]")).find(candidate => candidate.querySelector("span")?.textContent?.trim() === label)
      const regular = row?.querySelector("[data-hours-regular]")
      if (regular) regular.checked = true
    })
    this.syncRegularHoursUi()
  }

  applyClosedDays(text) {
    const closedLabels = text
      .split(/[・、,\s/]+/)
      .map((s) => s.trim())
      .filter(Boolean)

    this.element.querySelectorAll("[data-hours-row]").forEach((row) => {
      const label = row.querySelector("span")?.textContent?.trim()
      const checkbox = row.querySelector("[data-hours-open]")
      if (!checkbox || !label) return

      if (label === "祝前" || label === "祝後") {
        // 個別の営業時間行が後続処理で見つかった場合だけオンにする。
        checkbox.checked = false
        return
      }

      checkbox.checked = !(closedLabels.includes(label) || closedLabels.includes(`${label}曜`))
    })
  }

  applyOpeningLines(text) {
    text.split(/\r?\n|\//).forEach((rawLine) => {
      const line = rawLine.trim()
      if (!line) return

      const label = line.match(/^(月|火|水|木|金|土|日|祝日|祝前|祝後)\s/)?.[1]
      if (!label) return

      const row = Array.from(this.element.querySelectorAll("[data-hours-row]")).find((candidate) => {
        return candidate.querySelector("span")?.textContent?.trim() === label
      })

      if (!row) return
      this.applyLineToRow(row, line)
    })
  }

  applyHolidayLine(text) {
    const lines = text
      .split(/\r?\n|\/|、/)
      .map((line) => line.trim())
      .filter(Boolean)

    lines.forEach((line) => {
      const label = line.match(/^(祝日|祝前|祝後)\s/)?.[1] || "祝日"

      const row = Array.from(this.element.querySelectorAll("[data-hours-row]")).find((candidate) => {
        return candidate.querySelector("span")?.textContent?.trim() === label
      })

      if (!row) return
      this.applyLineToRow(row, line)
    })
  }

  applyLineToRow(row, line) {
    const checkbox = row.querySelector("[data-hours-open]")
    if (checkbox) checkbox.checked = true

    const cleanLine = line.replace(/^(月|火|水|木|金|土|日|祝前|祝後|祝日)\s*/, "").trim()
    const [hoursPart, smokingPart] = cleanLine.split("（喫煙可：")

    const ranges = hoursPart.match(/\d{1,2}:\d{2}\s*[-〜~－–—]\s*\d{1,2}:\d{2}(?:（L\.O\. \d{1,2}:\d{2}）)?/g) || []

    row.dataset.lastOrder1 = ""
    row.dataset.lastOrder2 = ""

    if (ranges[0]) {
      const [start, end] = this.parseRange(ranges[0])
      this.setSelect(row, "[data-hours-start1]", start)
      this.setSelect(row, "[data-hours-end1]", end)

      const lo = ranges[0].match(/L\.O\. (\d{1,2}:\d{2})/)
      if (lo) row.dataset.lastOrder1 = lo[1]
    }

    if (ranges[1]) {
      const [start, end] = this.parseRange(ranges[1])
      this.setSelect(row, "[data-hours-start2]", start)
      this.setSelect(row, "[data-hours-end2]", end)

      const lo = ranges[1].match(/L\.O\. (\d{1,2}:\d{2})/)
      if (lo) row.dataset.lastOrder2 = lo[1]
    }

    const smokingSame = row.querySelector("[data-smoking-same]")

    const nonsmoking = row.querySelector("[data-smoking-nonsmoking]")
    if (smokingPart?.includes("終日禁煙") && nonsmoking) nonsmoking.checked = true

    if (smokingPart && !smokingPart.includes("営業時間中")) {
      if (smokingSame) smokingSame.checked = false

      const [start, end] = this.parseRange(smokingPart)
      this.setSelect(row, "[data-smoking-start]", start)
      this.setSelect(row, "[data-smoking-end]", end)
    } else if (!nonsmoking?.checked && smokingSame && row.dataset.smokingHoursUnknown !== "true" && row.querySelector("[data-smoking-hours-configured]")?.dataset.smokingHoursConfigured !== "true" && row.querySelector("[data-smoking-unavailable]")?.dataset.smokingUnavailable !== "true") {
      smokingSame.checked = true
    }
  }

  readHours(row) {
    return {
      fields: HOURS_FIELDS.map((selector) => {
        const field = row.querySelector(selector)
        return { selector, checkbox: field?.type === "checkbox" || selector === "[data-hours-regular]",
          value: (field?.type === "checkbox" || selector === "[data-hours-regular]") ? !!field?.checked : (field?.value || "") }
      }),
      metadata: Object.fromEntries(HOURS_METADATA.map((key) => [key, row.dataset[key] || ""]))
    }
  }

  writeHours(row, hours) {
    hours.fields.forEach(({ selector, checkbox, value }) => {
      const field = row.querySelector(selector)
      if (!field) return
      if (checkbox) field.checked = value
      else if (value) this.setSelect(row, selector, value)
      else field.value = ""
    })
    Object.assign(row.dataset, hours.metadata)
  }

  copyHours(event) {
    const row = event.currentTarget.closest("[data-hours-row]")
    if (!row) return
    this.copiedHours = this.readHours(row)
    this.copiedDay = row.querySelector("span")?.textContent?.trim() || "選択した曜日"
    this.updatePasteButtons()
    this.copyStatus(`${this.copiedDay}の設定をコピーしました。反映したい曜日の「ペースト」を押してください。`)
  }

  pasteHours(event) {
    const row = event.currentTarget.closest("[data-hours-row]")
    if (!row || !this.copiedHours) return
    if (this.regularHoursCopied(this.copiedHours) && !row.querySelector("[data-hours-regular]")) {
      this.copyStatus("通常の曜日と同じ設定は、祝日・祝前・祝後にペーストできます。")
      return
    }
    this.writeHours(row, this.copiedHours)
    this.rebuild()
    this.copyStatus(`${row.querySelector("span")?.textContent?.trim()}に${this.copiedDay}の設定をペーストしました。`)
  }

  updatePasteButtons() {
    this.element.querySelectorAll("[data-paste-hours]").forEach((button) => {
      button.disabled = !this.copiedHours
    })
  }

  copyStatus(message) {
    const status = this.element.querySelector("[data-hours-copy-status]")
    if (status) status.textContent = message
  }

  regularHoursCopied(hours) {
    return hours.fields.some(field => field.selector === "[data-hours-regular]" && field.value === true)
  }

  copyHoursToAll(sourceRow) {
    if (!sourceRow) return
    const hours = this.readHours(sourceRow)
    this.element.querySelectorAll("[data-hours-row]").forEach((row) => {
      if (row !== sourceRow && (!this.regularHoursCopied(hours) || row.querySelector("[data-hours-regular]"))) this.writeHours(row, hours)
    })
    this.rebuild()
    this.copyStatus("他の日に設定を反映しました。")
  }

  syncRegularHoursUi() {
    this.element.querySelectorAll("[data-hours-row]").forEach(row => {
      const regular = row.querySelector("[data-hours-regular]")?.checked || false
      const fields = ["[data-hours-open]", "[data-hours-start1]", "[data-hours-end1]", "[data-hours-start2]", "[data-hours-end2]"]
      fields.forEach(selector => {
        const field = row.querySelector(selector)
        if (field) field.disabled = regular
      })
    })
  }

  regularHoursLine(row, label) {
    const start = row.querySelector("[data-smoking-start]")?.value
    const end = row.querySelector("[data-smoking-end]")?.value
    if (row.querySelector("[data-smoking-nonsmoking]")?.checked) return `${label} 通常の曜日と同じ（喫煙可：終日禁煙）`
    if (!row.querySelector("[data-smoking-same]")?.checked && start && end) {
      return `${label} 通常の曜日と同じ（喫煙可：${[`${start}-${end}`, row.dataset.extraSmokingRanges].filter(Boolean).join(", ")}）`
    }
    if (row.dataset.smokingHoursUnknown === "true") return `${label} 通常の曜日と同じ（喫煙可：時間未設定）`
    return `${label} 通常の曜日と同じ`
  }

  rebuild() {
    this.syncRegularHoursUi()
    const smokingLines = []
    const openingLines = []
    const holidayLines = []
    const closedDays = []

    this.element.querySelectorAll("[data-hours-row]").forEach((row) => {
      const label = row.querySelector("span")?.textContent?.trim()
      const open = row.querySelector("[data-hours-open]")?.checked
      const usesWeekdayFallback = label === "祝前" || label === "祝後"

      const nonsmoking = row.querySelector("[data-smoking-nonsmoking]")?.checked
      if (nonsmoking && label) smokingLines.push(`${label} 喫煙不可`)

      if (row.querySelector("[data-hours-regular]")?.checked) {
        const line = this.regularHoursLine(row, label)
        holidayLines.push(line)
        const smoking = line.match(/（喫煙可：([^）]*)）/)?.[1]
        if (!nonsmoking && smoking) smokingLines.push(`${label} ${smoking}`)
        return
      }

      if (!open) {
        // 祝前・祝後は未設定なら通常の曜日営業時間に従う。
        // 明示的な行がある場合だけ特別営業時間として保存する。
        if (label && !usesWeekdayFallback) closedDays.push(label)
        return
      }

      const start1 = row.querySelector("[data-hours-start1]")?.value
      const end1 = row.querySelector("[data-hours-end1]")?.value
      const start2 = row.querySelector("[data-hours-start2]")?.value
      const end2 = row.querySelector("[data-hours-end2]")?.value

      const range1 = this.rangeText(start1, end1)
      const range2 = this.rangeText(start2, end2)

      const lastOrder1 = row.dataset.lastOrder1
      const lastOrder2 = row.dataset.lastOrder2

      let hours = [
        range1 ? `${range1}${lastOrder1 ? `（L.O. ${lastOrder1}）` : ""}` : "",
        range2 ? `${range2}${lastOrder2 ? `（L.O. ${lastOrder2}）` : ""}` : ""
      ].filter(Boolean).join(", ")

      if (!hours) hours = "営業時間未設定"

      const smokingSame = row.querySelector("[data-smoking-same]")?.checked
      const smokingStart = row.querySelector("[data-smoking-start]")?.value
      const smokingEnd = row.querySelector("[data-smoking-end]")?.value

      let smoking = ""

      if (nonsmoking) {
        smoking = "（喫煙可：終日禁煙）"
      } else if (!smokingSame && (!smokingStart || !smokingEnd) && row.dataset.smokingHoursUnknown === "true") {
        smoking = "（喫煙可：時間未設定）"
      } else if (!smokingSame && smokingStart && smokingEnd) {
        smoking = `（喫煙可：${[`${smokingStart}-${smokingEnd}`, row.dataset.extraSmokingRanges].filter(Boolean).join(", ")}）`
      }

      if (!nonsmoking) {
        const allowed = smokingSame ? [range1, range2].filter(Boolean).join(", ") :
          (smokingStart && smokingEnd ? [this.rangeText(smokingStart, smokingEnd), row.dataset.extraSmokingRanges].filter(Boolean).join(", ") : "")
        smokingLines.push(`${label} ${allowed || "時間未設定"}`)
      }

      const line = `${label} ${hours}${smoking}`

      if (label === "祝日" || label === "祝前" || label === "祝後") {
        holidayLines.push(line)
      } else {
        openingLines.push(line)
      }
    })

    if (this.smokingText) this.smokingText.value = smokingLines.join("\n")

    if (this.openingText) {
      this.openingText.value = openingLines.concat(holidayLines).join("\n")
    }

    if (this.holidayText) {
      this.holidayText.value = ""
    }

    if (this.closedText) {
      this.closedText.value = closedDays.length ? closedDays.join("・") : "なし"
    }
  }
}
