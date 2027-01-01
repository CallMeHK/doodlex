import qrcode from "../vendor/qrcode.mjs"

const themeButton = document.getElementById("party-theme")
if (themeButton) {
  const root = document.documentElement
  themeButton.setAttribute("aria-pressed", root.dataset.theme === "dark")
  themeButton.addEventListener("click", () => {
    const dark = root.dataset.theme !== "dark"
    root.dataset.theme = dark ? "dark" : "light"
    themeButton.setAttribute("aria-pressed", dark)
    try { localStorage.setItem("party-theme", root.dataset.theme) } catch {}
  })
}

export function partyParams() {
  const match = location.pathname.match(/^\/party-tracker\/session\/([a-f0-9-]{36})(?:\/|$)/i)
  if (!match) return {}
  try {
    return {
      party_grant: sessionStorage.getItem("grant-" + match[1].toLowerCase()),
      party_name: sessionStorage.getItem("name-" + match[1].toLowerCase())
    }
  } catch { return {} }
}

window.addEventListener("phx:party-name", ({detail}) => {
  try { sessionStorage.setItem("name-" + detail.id, detail.name) } catch {}
})

window.addEventListener("phx:party-grant", ({detail}) => {
  try { sessionStorage.setItem("grant-" + detail.id, detail.token) } catch {}
})

window.addEventListener("phx:party-export", ({detail}) => {
  const link = document.createElement("a")
  link.href = URL.createObjectURL(new Blob([detail.json], {type: "application/json"}))
  link.download = "character.json"
  link.click()
  setTimeout(() => URL.revokeObjectURL(link.href), 5000)
})

function recent() {
  try {
    const list = JSON.parse(localStorage.getItem("campaigns")) || [JSON.parse(localStorage.getItem("recentSession"))]
    return list.filter(item => item && /^[a-f0-9-]{36}$/i.test(item.id) && typeof item.name === "string")
  } catch { return [] }
}

function remember(el) {
  const {id, name, archived} = el.dataset
  const list = recent().filter(item => item.id !== id)
  if (archived !== "true") list.unshift({id, name})
  try { localStorage.setItem("campaigns", JSON.stringify(list.slice(0, 10))) } catch {}
}

export const hooks = {
  Campaigns: {
    mounted() {
      const list = recent()
      if (!list.length) return
      const title = document.createElement("h4")
      title.textContent = "Recent campaigns"
      this.el.append(title)
      for (const {id, name} of list) {
        const link = document.createElement("a")
        link.href = "/party-tracker/session/" + id
        link.textContent = name
        this.el.append(link, document.createElement("br"))
      }
    }
  },
  Invite: {
    mounted() {
      const url = location.origin + this.el.dataset.path
      const code = qrcode(0, "M")
      code.addData(url)
      code.make()
      this.src = code.createDataURL(5, 20)
      this.updated()
      this.el.onclick = async event => {
        const kind = event.target.dataset.copy
        if (!kind) return
        const value = kind === "url" ? url : this.el.querySelector("b").textContent
        const output = this.el.querySelector("output")
        try {
          if (kind === "qr") {
            const image = this.el.querySelector("img")
            const canvas = document.createElement("canvas")
            canvas.width = image.naturalWidth
            canvas.height = image.naturalHeight
            canvas.getContext("2d").drawImage(image, 0, 0)
            const png = new Promise(resolve => canvas.toBlob(resolve, "image/png"))
            await navigator.clipboard.write([new ClipboardItem({"image/png": png})])
          } else {
            await navigator.clipboard.writeText(value)
          }
          output.textContent = "Copied"
        } catch {
          output.textContent = kind === "qr" ? "Use the image menu to save the QR code." : value
        }
      }
    },
    updated() {
      this.el.querySelector("img").src = this.src
      remember(this.el)
    }
  },
  ImportCharacter: {
    mounted() {
      this.el.onsubmit = async event => {
        event.preventDefault()
        const file = this.el.querySelector("input[type=file]").files[0]
        const output = this.el.querySelector("output")
        output.textContent = ""
        if (!file || file.size > 200000) {
          output.textContent = "Select a JSON file up to 200 KB."
          return
        }
        const json = await file.text()
        this.pushEvent("import", {json, pin: this.el.elements.pin?.value})
        this.el.reset()
      }
    }
  },
  Portrait: {
    mounted() {
      const field = this.el.querySelector('input[type="hidden"]')
      const url = this.el.querySelector('[name="portrait_url"]')
      const picker = this.el.querySelector('input[type="file"]')
      const zone = this.el.querySelector(".portrait-upload")
      const output = this.el.querySelector("output")
      let selection = 0

      const status = (message, error = false) => {
        output.textContent = message
        output.toggleAttribute("data-error", error)
      }
      const select = value => {
        selection++
        picker.value = ""
        picker.setCustomValidity("")
        status("")
        field.value = value
        url.value = value.startsWith("data:") ? "" : value
        field.dispatchEvent(new Event("input", {bubbles: true}))
      }
      url.oninput = () => {
        selection++
        picker.value = ""
        picker.setCustomValidity("")
        status("")
        field.value = url.value
      }
      this.el.onclick = event => {
        const button = event.target.closest("[data-portrait]")
        if (button) select("/images/" + button.dataset.portrait + ".svg")
      }
      const prepare = async file => {
        if (!file) return
        const current = ++selection
        picker.setCustomValidity("Wait for the portrait to finish processing.")
        status("Preparing portrait…")
        try {
          if (file.size > 10000000 || !["image/png", "image/jpeg", "image/webp"].includes(file.type)) throw Error()
          const image = await createImageBitmap(file)
          try {
            if (current !== selection || !this.el.isConnected) return
            const canvas = document.createElement("canvas")
            const scale = Math.min(1, 256 / Math.max(image.width, image.height))
            canvas.width = Math.max(1, Math.round(image.width * scale))
            canvas.height = Math.max(1, Math.round(image.height * scale))
            const ctx = canvas.getContext("2d")
            ctx.fillStyle = "#f4ede2"
            ctx.fillRect(0, 0, canvas.width, canvas.height)
            ctx.drawImage(image, 0, 0, canvas.width, canvas.height)
            select(canvas.toDataURL("image/jpeg", 0.8))
            status("Portrait ready. Save the character to keep it.")
          } finally {
            image.close()
          }
        } catch {
          if (current !== selection) return
          picker.value = ""
          const message = "Could not read the image. Choose a PNG, JPEG or WebP up to 10 MB."
          picker.setCustomValidity(message)
          status(message, true)
        }
      }
      picker.onchange = () => prepare(picker.files[0])
      zone.ondragover = event => {
        event.preventDefault()
        zone.classList.add("dragging")
      }
      zone.ondragleave = () => zone.classList.remove("dragging")
      zone.ondrop = event => {
        event.preventDefault()
        zone.classList.remove("dragging")
        prepare(event.dataTransfer.files[0])
      }
    }
  }
}
