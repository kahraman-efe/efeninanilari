import { useState } from 'react'
import { supabase } from '../supabase'

// Aynı tarayıcıdan art arda yorum gönderilmesini engellemek için bekleme süresi.
// Asıl sınır veritabanında (IP başına 10 dakikada 3 yorum), bu sadece ilk kalkan.
const COOLDOWN_MS = 30_000
const LAST_SENT_KEY = 'efeninanilari:lastCommentAt'

function getLastSent() {
  try {
    return Number(localStorage.getItem(LAST_SENT_KEY)) || 0
  } catch {
    return 0
  }
}

function setLastSent() {
  try {
    localStorage.setItem(LAST_SENT_KEY, String(Date.now()))
  } catch {
    // localStorage kapalıysa bekleme süresi uygulanmaz, sorun değil
  }
}

function CommentForm({ onSuccess, onError }) {
  const [name, setName] = useState('')
  const [content, setContent] = useState('')
  // Bot tuzağı: insanlar bu alanı görmez, botlar genelde doldurur
  const [website, setWebsite] = useState('')
  const [loading, setLoading] = useState(false)

  const resetForm = () => {
    setName('')
    setContent('')
  }

  const handleSubmit = async (e) => {
    e.preventDefault()

    const trimmedName = name.trim()
    const trimmedContent = content.trim()

    if (!trimmedName || !trimmedContent) {
      onError('Lütfen adınızı ve yorumunuzu yazın.')
      return
    }

    // Bot tuzağı doluysa sessizce başarılı gibi davran, hiçbir şey gönderme
    if (website) {
      resetForm()
      onSuccess()
      return
    }

    const waitMs = COOLDOWN_MS - (Date.now() - getLastSent())
    if (waitMs > 0) {
      onError(`Yeni yorum için ${Math.ceil(waitMs / 1000)} saniye bekle.`)
      return
    }

    setLoading(true)

    const { error } = await supabase.from('comments').insert([
      {
        name: trimmedName,
        content: trimmedContent,
      },
    ])

    if (error) {
      onError(
        error.message?.includes('Çok fazla yorum')
          ? 'Çok fazla yorum gönderdin, lütfen biraz sonra tekrar dene.'
          : 'Yorum gönderilirken bir hata oluştu.'
      )
    } else {
      setLastSent()
      resetForm()
      onSuccess()
    }

    setLoading(false)
  }

  return (
    <form className="comment-form" onSubmit={handleSubmit}>
      <input
        type="text"
        placeholder="Adınız"
        value={name}
        onChange={(e) => setName(e.target.value)}
        maxLength={50}
        className="comment-input"
      />

      <textarea
        placeholder="Yorumunuzu yazın..."
        value={content}
        onChange={(e) => setContent(e.target.value)}
        maxLength={1000}
        className="comment-textarea"
      />

      <div className="comment-hp" aria-hidden="true">
        <label>
          Web siteniz
          <input
            type="text"
            name="website"
            tabIndex={-1}
            autoComplete="off"
            value={website}
            onChange={(e) => setWebsite(e.target.value)}
          />
        </label>
      </div>

      <button type="submit" disabled={loading} className="comment-submit">
        {loading ? 'Gönderiliyor...' : 'Yorum Gönder'}
      </button>
    </form>
  )
}

export default CommentForm
