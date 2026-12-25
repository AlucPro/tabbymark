(() => {
  const root = document.documentElement
  const $ = selector => document.querySelector(selector)
  const A4 = { width: 595.28, height: 841.89 }
  const MARGIN_X = 48
  const MARGIN_Y = 54
  let payload = null
  let paging = null
  let previousFormat = 'pdf'
  let baseHan = ''
  let baseHanInline = ''
  let baseHanPriority = ''
  let missingImages = []

  const frame = () => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)))
  const round = value => Math.round(value * 100) / 100

  function waitForImage(image, timeoutMs = 15000) {
    image.loading = 'eager'
    const decoded = image.complete
      ? (image.naturalWidth ? image.decode().then(() => true, () => false) : Promise.resolve(false))
      : new Promise(resolve => {
        image.addEventListener('load', () => image.decode().then(() => resolve(true), () => resolve(false)), { once: true })
        image.addEventListener('error', () => resolve(false), { once: true })
      })
    return new Promise(resolve => {
      const timer = setTimeout(() => resolve(false), timeoutMs)
      decoded.then(result => { clearTimeout(timer); resolve(result) }, () => { clearTimeout(timer); resolve(false) })
    })
  }

  function readOptions() {
    return {
      format: $('#export-format').value,
      palette: $('#export-palette').value,
      texture: $('#export-texture').value,
      orientation: $('#export-orientation').value,
    }
  }

  function safeHan(value) {
    const first = (value || '').split(',')[0].trim().replace(/^["']|["']$/g, '').toLowerCase()
    if (!first || ['hiragino sans gb', 'hiragino mincho pron', 'app wenkai', 'lxgw wenkai', 'hanamina'].includes(first)) return null
    if (/song|ming|serif/.test(first)) return '"Hiragino Mincho ProN", "App WenKai", "Songti SC", serif'
    if (/kai/.test(first)) return '"App WenKai", "Hiragino Mincho ProN", "Kaiti SC", serif'
    return '"Hiragino Sans GB", "App WenKai", "PingFang SC", sans-serif'
  }

  function applyPdfFont(isPdf) {
    if (!payload) return
    const replacement = isPdf ? safeHan(baseHan) : null
    if (replacement) root.style.setProperty('--han', replacement)
    else if (baseHanInline) root.style.setProperty('--han', baseHanInline, baseHanPriority)
    else root.style.removeProperty('--han')
  }

  function applyOptions() {
    const options = readOptions()
    root.classList.toggle('export-plain', options.palette === 'plain')
    root.dataset.texture = options.texture === 'follow' ? (payload?.data?.texture || 'none') : options.texture
    applyPdfFont(options.format === 'pdf')
  }

  function updateFormatUi() {
    const jpg = $('#export-format').value === 'jpg'
    $('#export-orientation-label').hidden = jpg
    $('#export-orientation').disabled = jpg
  }

  function updateWarnings() {
    const messages = []
    if (missingImages.length) {
      const names = [...new Set(missingImages)].slice(0, 4).join('、')
      messages.push('有 ' + missingImages.length + ' 张图片未能载入，将以占位继续' + (names ? '：' + names : '') + '。')
    }
    const body = $('#body')
    const width = body.clientWidth
    const wide = [...body.querySelectorAll('table')].filter(table =>
      table.scrollWidth > table.clientWidth + 1 || table.getBoundingClientRect().width > width + 1)
    if (wide.length) {
      messages.push('有 ' + wide.length + ' 个表格较宽，已优先在单元格内换行；如仍超出页宽，可将 PDF 纸张方向改为横向。')
    }
    $('#export-warnings').textContent = messages.join(' ')
    $('#export-warnings').hidden = !messages.length
  }

  async function setArticle(next) {
    payload = next
    root.classList.remove('export-plain', 'export-paging')
    root.style.cssText = next.style || ''
    for (const [key, value] of Object.entries(next.data || {})) {
      const attribute = 'data-' + key.replace(/[A-Z]/g, character => '-' + character.toLowerCase())
      if (value) root.setAttribute(attribute, value)
      else root.removeAttribute(attribute)
    }
    root.lang = next.lang || 'zh-CN'
    const body = $('#body')
    $('#reading').style.cssText = next.surfaceStyle || ''
    body.lang = root.lang
    body.innerHTML = next.html || ''
    baseHanInline = root.style.getPropertyValue('--han')
    baseHanPriority = root.style.getPropertyPriority('--han')
    baseHan = getComputedStyle(root).getPropertyValue('--han').trim()
    $('#export-document-name').textContent = next.title || ''
    document.title = '导出 · ' + (next.title || '未命名')
    $('#export-format').value = 'pdf'
    $('#export-palette').value = 'plain'
    $('#export-texture').value = 'follow'
    $('#export-orientation').value = 'portrait'
    previousFormat = 'pdf'
    missingImages = []
    updateFormatUi()
    await document.fonts.ready
    const images = [...body.querySelectorAll('img')]
    const loaded = await Promise.all(images.map(image => waitForImage(image)))
    if (payload !== next) return false
    for (const [index, image] of images.entries()) {
      if (loaded[index] && image.complete && image.naturalWidth > 0) continue
      const alt = image.alt || '未命名图片'
      missingImages.push(alt)
      const placeholder = document.createElement('span')
      placeholder.className = 'export-missing'
      placeholder.textContent = '[图片未载入' + (image.alt ? '：' + image.alt : '') + ']'
      image.replaceWith(placeholder)
    }
    applyOptions()
    updateWarnings()
    $('#export-status').textContent = '已载入。字体和本地图片就绪，可按「导出…」选择保存位置。'
    $('#export-go').disabled = false
    return true
  }

  function fitFigures(contentHeight) {
    for (const figure of document.querySelectorAll('#body > figure')) {
      if (figure.getBoundingClientRect().height <= contentHeight + 0.5) continue
      const image = figure.querySelector('img')
      if (!image) continue
      paging.imageStyles.push([image, image.getAttribute('style')])
      const extra = figure.getBoundingClientRect().height - image.getBoundingClientRect().height
      const limit = Math.max(contentHeight - extra - 2, 80)
      image.style.setProperty('max-height', limit + 'px', 'important')
      image.style.setProperty('width', 'auto', 'important')
      image.style.setProperty('height', 'auto', 'important')
      image.style.setProperty('max-width', '100%', 'important')
      image.style.setProperty('display', 'block', 'important')
      image.style.setProperty('margin-left', 'auto', 'important')
      image.style.setProperty('margin-right', 'auto', 'important')
      image.style.setProperty('padding-bottom', '0', 'important')
    }
  }

  function visualLines(element) {
    const walker = document.createTreeWalker(element, NodeFilter.SHOW_TEXT)
    const lines = []
    let node
    while ((node = walker.nextNode())) {
      const value = node.nodeValue
      let offset = 0
      for (const character of value) {
        const end = offset + character.length
        const range = document.createRange()
        range.setStart(node, offset)
        range.setEnd(node, end)
        const rect = [...range.getClientRects()].find(item => item.height > 0.5)
        const top = rect ? round(rect.top) : null
        let line = lines.at(-1)
        if (top !== null && (!line || Math.abs(line.top - top) > 0.75)) {
          line = { top, start: [node, offset], end: [node, end] }
          lines.push(line)
        } else if (line) {
          line.end = [node, end]
        }
        offset = end
      }
    }
    return lines
  }

  function rangeForLines(lines, first, afterLast) {
    const range = document.createRange()
    range.setStart(...lines[first].start)
    range.setEnd(...lines[afterLast - 1].end)
    return range
  }

  function splitTallBlocks(contentHeight) {
    for (const block of [...$('#body').children]) {
      if (block.getBoundingClientRect().height <= contentHeight - 1) continue
      const lines = visualLines(block)
      if (!lines.length) throw new Error('有一个内容块超出单页高度，无法安全分页。')
      if (lines.length > 100000) throw new Error('单个内容块过长，暂时无法安全分页。')
      const parent = block.parentNode
      const previous = block.previousElementSibling
      const headingSpan = previous && /^H[1-6]$/.test(previous.tagName)
        ? block.getBoundingClientRect().top - previous.getBoundingClientRect().top : 0
      const firstChunkLimit = contentHeight - headingSpan
      if (headingSpan > 0 && firstChunkLimit < 1) {
        throw new Error('标题和后续内容无法放进同一页，请缩短标题或调整版式。')
      }
      const makeChunk = (first, afterLast) => {
        const chunk = block.cloneNode(false)
        chunk.append(rangeForLines(lines, first, afterLast).cloneContents())
        return chunk
      }
      const chunks = []
      let first = 0
      while (first < lines.length) {
        const chunkLimit = first === 0 && headingSpan > 0 ? firstChunkLimit : contentHeight
        let best = first + 1
        let low = best
        let high = lines.length
        while (low <= high) {
          const middle = Math.floor((low + high) / 2)
          const candidate = makeChunk(first, middle)
          parent.insertBefore(candidate, block)
          const height = candidate.getBoundingClientRect().height
          candidate.remove()
          if (height <= chunkLimit + 0.5) {
            best = middle
            low = middle + 1
          } else {
            high = middle - 1
          }
        }
        const chunk = makeChunk(first, best)
        if (chunk.getBoundingClientRect().height > chunkLimit + 0.5) {
          throw new Error('有一行内容高于单页可用区域，无法安全分页。')
        }
        chunks.push(chunk)
        first = best
      }
      if (chunks.length < 2) continue
      for (const chunk of chunks) parent.insertBefore(chunk, block)
      block.remove()
    }
  }

  function computePages(contentHeight) {
    const body = $('#body')
    const base = body.getBoundingClientRect().top
    const blocks = [...body.children].map(element => {
      const rect = element.getBoundingClientRect()
      return { element, top: round(rect.top - base), bottom: round(rect.bottom - base), height: rect.height }
    })
    const totalHeight = blocks.length ? Math.max(...blocks.map(block => block.bottom)) : 0
    paging.blockRanges = blocks
    if (totalHeight <= contentHeight + 0.5) return [{ start: 0, end: totalHeight }]
    const candidates = new Set([0])
    for (const block of blocks) {
      candidates.add(block.top)
      candidates.add(block.bottom)
    }
    const cuts = [...candidates].filter(value => value >= 0 && value <= totalHeight + 0.01).sort((a, b) => a - b)
    const nextStartFor = end => {
      if (blocks.some(block => Math.abs(block.top - end) <= 0.5)) return end
      if (blocks.some(block => block.top < end - 0.5 && block.bottom > end + 0.5)) return end
      return blocks.find(block => block.top > end + 0.5)?.top ?? end
    }
    const pages = []
    let start = 0
    let guard = 0
    while (start < totalHeight - 0.5) {
      if (++guard > 2000) throw new Error('文稿页数超过安全上限，已停止导出。')
      if (start + contentHeight >= totalHeight - 0.5) {
        pages.push({ start, end: totalHeight })
        break
      }
      const limit = start + contentHeight
      let next = null
      for (const cut of cuts) {
        if (cut > start + 1 && cut <= limit + 0.01) next = cut
        else if (cut > limit) break
      }
      if (next === null) next = limit
      const last = blocks.filter(block => block.top < next - 0.5).at(-1)
      if (last && /^H[1-6]$/.test(last.element.tagName) && last.top > start + 1 && last.bottom <= next + 0.5) {
        next = last.top
      }
      if (next <= start + 1) throw new Error('分页位置没有前进，已停止导出以避免丢失内容。')
      pages.push({ start, end: next })
      const nextStart = nextStartFor(next)
      start = nextStart > start + 1 ? nextStart : next
    }
    if (!pages.length || pages.at(-1).end < totalHeight - 0.5) {
      throw new Error('分页没有覆盖文稿末尾，已停止导出。')
    }
    return pages
  }

  async function beginPaging(options) {
    if (!payload) throw new Error('没有可导出的文稿。')
    options = { format: 'pdf', palette: 'plain', texture: 'follow', orientation: 'portrait', ...options }
    $('#export-format').value = options.format
    $('#export-palette').value = options.palette
    $('#export-texture').value = options.texture
    $('#export-orientation').value = options.orientation
    previousFormat = options.format
    updateFormatUi()
    applyOptions()
    const landscape = options.format === 'pdf' && options.orientation === 'landscape'
    const width = landscape ? A4.height : A4.width
    const height = landscape ? A4.width : A4.height
    const contentWidth = width - MARGIN_X * 2
    const contentHeight = height - MARGIN_Y * 2
    const preview = $('#export-preview')
    const reading = $('#reading')
    const main = $('#reading > main')
    const body = $('#body')
    paging = {
      pages: [], width, height, contentWidth, contentHeight,
      savedPreviewStyle: preview.style.cssText, savedMainStyle: main.style.cssText,
      savedReadingStyle: reading.style.cssText, savedBodyStyle: body.style.cssText, imageStyles: [],
      originalBodyChildren: [...body.children],
    }
    root.classList.add('export-paging')
    preview.style.position = 'absolute'
    preview.style.left = '0'
    preview.style.top = '0'
    preview.style.width = width + 'px'
    preview.style.height = height + 'px'
    preview.style.padding = MARGIN_Y + 'px ' + MARGIN_X + 'px'
    preview.style.margin = '0'
    preview.style.boxSizing = 'border-box'
    preview.style.overflow = 'hidden'
    const readingBackground = getComputedStyle(reading).backgroundColor
    preview.style.background = readingBackground === 'rgba(0, 0, 0, 0)' ? 'var(--paper)' : readingBackground
    preview.style.setProperty('--export-page-content-height', contentHeight + 'px')
    const gutter = 40
    reading.style.width = (contentWidth + gutter * 2) + 'px'
    reading.style.marginLeft = -gutter + 'px'
    reading.style.paddingLeft = gutter + 'px'
    reading.style.paddingRight = gutter + 'px'
    reading.style.height = contentHeight + 'px'
    reading.style.minHeight = '0'
    reading.style.overflow = 'hidden'
    reading.style.flex = 'none'
    main.style.setProperty('width', contentWidth + 'px', 'important')
    main.style.setProperty('max-width', 'none', 'important')
    main.style.setProperty('margin', '0', 'important')
    main.style.setProperty('padding', '0', 'important')
    body.style.transform = 'translateY(0)'
    window.scrollTo(0, 0)
    await frame()
    fitFigures(contentHeight)
    await frame()
    splitTallBlocks(contentHeight)
    await frame()
    paging.pages = computePages(contentHeight)
    updateWarnings()
    return JSON.stringify({
      pages: paging.pages.length, width, height, warnings: $('#export-warnings').textContent,
    })
  }

  async function showPage(index) {
    if (!paging || !paging.pages[index]) throw new RangeError('没有这一页。')
    const page = paging.pages[index]
    for (const block of paging.blockRanges || []) {
      const visible = block.top < page.end - 0.5 && block.bottom > page.start + 0.5
      block.element.hidden = !visible
      block.element.classList.remove('export-page-start')
    }
    const first = (paging.blockRanges || []).find(block =>
      block.top < page.end - 0.5 && block.bottom > page.start + 0.5)
    if (first) first.element.classList.add('export-page-start')
    await frame()
    const rect = $('#export-preview').getBoundingClientRect()
    return JSON.stringify({ x: rect.x, y: rect.y, width: rect.width, height: rect.height })
  }

  function endPaging() {
    if (!paging) return true
    const preview = $('#export-preview')
    const reading = $('#reading')
    const main = $('#reading > main')
    const body = $('#body')
    root.classList.remove('export-paging')
    for (const block of paging.blockRanges || []) {
      block.element.hidden = false
      block.element.classList.remove('export-page-start')
    }
    preview.style.cssText = paging.savedPreviewStyle
    reading.style.cssText = paging.savedReadingStyle
    main.style.cssText = paging.savedMainStyle
    body.style.cssText = paging.savedBodyStyle
    for (const [image, style] of paging.imageStyles) {
      if (style === null) image.removeAttribute('style')
      else image.setAttribute('style', style)
    }
    for (const child of paging.originalBodyChildren) {
      child.hidden = false
      child.classList.remove('export-page-start')
    }
    body.replaceChildren(...paging.originalBodyChildren)
    paging = null
    root.classList.toggle('export-plain', $('#export-palette').value === 'plain')
    applyOptions()
    updateWarnings()
    return true
  }

  async function exportNow() {
    if (!payload || $('#export-go').disabled) return
    const button = $('#export-go')
    button.disabled = true
    $('#export-status').textContent = '正在导出…'
    try {
      const result = await window.webkit.messageHandlers.exporter.postMessage({
        type: 'export', options: readOptions(),
      })
      if (result?.cancelled) {
        $('#export-status').textContent = result.message || '已取消。'
      } else if (result?.ok) {
        $('#export-status').textContent = '已导出 ' + result.files.length + ' 个文件：' + result.files.join('、')
      } else {
        $('#export-status').textContent = '导出未完成。'
      }
    } catch (error) {
      $('#export-status').textContent = '导出失败：' + (error?.message || error)
    } finally {
      button.disabled = false
    }
  }

  $('#export-format').addEventListener('change', () => {
    const next = $('#export-format').value
    const oldDefault = previousFormat === 'jpg' ? 'reading' : 'plain'
    if ($('#export-palette').value === oldDefault) {
      $('#export-palette').value = next === 'jpg' ? 'reading' : 'plain'
    }
    previousFormat = next
    updateFormatUi()
    applyOptions()
  })
  for (const id of ['export-palette', 'export-texture', 'export-orientation']) {
    $('#' + id).addEventListener('change', () => { applyOptions(); updateWarnings() })
  }
  $('#export-cancel').addEventListener('click', () => {
    window.webkit.messageHandlers.exporter.postMessage({ type: 'cancel' })
  })
  $('#export-go').addEventListener('click', exportNow)
  document.addEventListener('click', event => {
    const link = event.target.closest('a')
    if (!link) return
    const href = link.getAttribute('href') || ''
    event.preventDefault()
    if (href.startsWith('#')) {
      try {
        const raw = decodeURIComponent(href.slice(1))
        const target = document.getElementById('article-' + raw) || document.getElementById(raw)
        target?.scrollIntoView({ behavior: 'smooth', block: 'start' })
      } catch {}
    } else if (/^https?:\/\//i.test(href)) {
      window.webkit.messageHandlers.exporter.postMessage({ type: 'external', href }).catch(() => {})
    }
  })

  window.tabbymarkExport = {
    setArticle, beginPaging, showPage, endPaging, readOptions,
    setFormat(format) { $('#export-format').value = format; previousFormat = format; updateFormatUi(); applyOptions(); return true },
    setStatus(text) { $('#export-status').textContent = text; return true },
    setBusy(busy, text) {
      $('#export-go').disabled = !!busy
      $('#export-cancel').disabled = !!busy
      if (text) $('#export-status').textContent = text
      return true
    },
    state() {
      return JSON.stringify({
        ready: !!payload, missing: missingImages, options: readOptions(), paging: !!paging,
        pages: paging?.pages.length ?? 0,
      })
    },
  }
  $('#export-go').disabled = true
})()
