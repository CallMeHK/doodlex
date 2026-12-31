import qrcode from "../vendor/qrcode.mjs"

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
      const field = this.el.closest("form").elements["character_form[character_picture]"]
      const select = url => {
        field.value = url
        field.dispatchEvent(new Event("input", {bubbles: true}))
      }
      this.el.onclick = event => {
        const button = event.target.closest("[data-portrait]")
        if (button) select("/images/" + button.dataset.portrait + ".svg")
      }
      this.el.onchange = async event => {
        const file = event.target.files[0]
        if (!file) return
        const output = this.el.querySelector("output")
        try {
          if (file.size > 10000000 || !["image/png","image/jpeg","image/webp"].includes(file.type)) throw Error()
          const image = await createImageBitmap(file)
          const canvas = document.createElement("canvas")
          const scale = Math.min(1, 256 / Math.max(image.width, image.height))
          canvas.width = Math.max(1, Math.round(image.width * scale))
          canvas.height = Math.max(1, Math.round(image.height * scale))
          const ctx = canvas.getContext("2d")
          ctx.fillStyle = "#f4ede2"
          ctx.fillRect(0, 0, canvas.width, canvas.height)
          ctx.drawImage(image, 0, 0, canvas.width, canvas.height)
          image.close()
          select(canvas.toDataURL("image/jpeg", 0.8))
          output.textContent = "Portrait ready"
        } catch { output.textContent = "Choose a PNG, JPEG or WebP under 10 MB." }
      }
    }
  }
}
