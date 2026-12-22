(function () {
  // Mobile menu toggle
  const menuToggle = document.getElementById('menuToggle');
  const mobileMenu = document.getElementById('mobileMenu');
  if (menuToggle && mobileMenu) {
    menuToggle.addEventListener('click', function () {
      const isOpen = mobileMenu.classList.toggle('open');
      menuToggle.setAttribute('aria-expanded', String(isOpen));
    });
  }

  // Toast helper
  const toastEl = document.getElementById('toast');
  let toastTimer = null;
  function showToast(msg) {
    if (!toastEl) return;
    toastEl.textContent = msg;
    toastEl.classList.add('show');
    if (toastTimer) clearTimeout(toastTimer);
    toastTimer = setTimeout(function () {
      toastEl.classList.remove('show');
    }, 2800);
  }

  // Screenshot filter tabs
  const filterBtns = document.querySelectorAll('.filter-btn');
  const shotCards = document.querySelectorAll('.shot-card');
  if (filterBtns.length && shotCards.length) {
    filterBtns.forEach(function (btn) {
      btn.addEventListener('click', function () {
        const cat = btn.getAttribute('data-filter');
        filterBtns.forEach(function (b) { b.classList.remove('active'); });
        btn.classList.add('active');
        shotCards.forEach(function (card) {
          const cardCat = card.getAttribute('data-cat');
          if (cat === 'all' || cardCat === cat) {
            card.classList.remove('hidden');
          } else {
            card.classList.add('hidden');
          }
        });
      });
    });
  }

  // Screenshot Lightbox Modal
  const lightbox = document.getElementById('lightbox');
  const lbImg = document.getElementById('lbImg');
  const lbTitle = document.getElementById('lbTitle');
  const lbCaption = document.getElementById('lbCaption');
  const lbClose = document.getElementById('lbClose');
  const lbPrev = document.getElementById('lbPrev');
  const lbNext = document.getElementById('lbNext');
  let visibleCards = [];
  let currentIdx = 0;

  function openLightbox(idx) {
    if (!lightbox || !visibleCards.length) return;
    currentIdx = (idx + visibleCards.length) % visibleCards.length;
    const card = visibleCards[currentIdx];
    const img = card.querySelector('img');
    if (lbImg && img) {
      lbImg.src = img.src;
      lbImg.alt = card.getAttribute('data-title') || '';
    }
    if (lbTitle) lbTitle.textContent = card.getAttribute('data-title') || '';
    if (lbCaption) lbCaption.textContent = card.getAttribute('data-caption') || '';
    lightbox.classList.add('open');
    document.body.style.overflow = 'hidden';
  }

  function closeLightbox() {
    if (!lightbox) return;
    lightbox.classList.remove('open');
    document.body.style.overflow = '';
  }

  if (shotCards.length && lightbox) {
    shotCards.forEach(function (card) {
      card.addEventListener('click', function () {
        visibleCards = Array.from(document.querySelectorAll('.shot-card:not(.hidden)'));
        const idx = visibleCards.indexOf(card);
        openLightbox(idx >= 0 ? idx : 0);
      });
    });
    if (lbClose) lbClose.addEventListener('click', closeLightbox);
    if (lbPrev) lbPrev.addEventListener('click', function () { openLightbox(currentIdx - 1); });
    if (lbNext) lbNext.addEventListener('click', function () { openLightbox(currentIdx + 1); });
    lightbox.addEventListener('click', function (e) {
      if (e.target === lightbox) closeLightbox();
    });
    document.addEventListener('keydown', function (e) {
      if (!lightbox.classList.contains('open')) return;
      if (e.key === 'Escape') closeLightbox();
      if (e.key === 'ArrowLeft') openLightbox(currentIdx - 1);
      if (e.key === 'ArrowRight') openLightbox(currentIdx + 1);
    });
  }

  // FAQ Accordion
  const faqBtns = document.querySelectorAll('.faq-q');
  faqBtns.forEach(function (btn) {
    btn.addEventListener('click', function () {
      const item = btn.closest('.faq-item');
      if (!item) return;
      const isOpen = item.classList.toggle('open');
      btn.setAttribute('aria-expanded', String(isOpen));
    });
  });

  // Contact Inquiry Form (WhatsApp + Copy)
  const contactForm = document.getElementById('contactForm');
  const copyInquiryBtn = document.getElementById('copyInquiryBtn');
  const formError = document.getElementById('formError');

  function buildInquiryText() {
    const nameEl = document.getElementById('cName');
    const shopEl = document.getElementById('cShop');
    const topicEl = document.getElementById('cTopic');
    const msgEl = document.getElementById('cMessage');
    const name = nameEl ? nameEl.value.trim() : '';
    const shop = shopEl ? shopEl.value.trim() : '';
    const topic = topicEl ? topicEl.value : 'General Support';
    const msg = msgEl ? msgEl.value.trim() : '';

    if (!name || !msg) {
      if (formError) {
        formError.textContent = 'Please enter your name and message before sending.';
        formError.classList.add('show');
      }
      return null;
    }
    if (formError) formError.classList.remove('show');
    const lines = [
      'Hello Anmol, I am reaching out regarding Raseedo POS.',
      'Name: ' + name
    ];
    if (shop) lines.push('Shop / Business: ' + shop);
    lines.push('Topic: ' + topic);
    lines.push('Message: ' + msg);
    return lines.join('\n');
  }

  if (contactForm) {
    contactForm.addEventListener('submit', function (e) {
      e.preventDefault();
      const text = buildInquiryText();
      if (!text) return;
      const url = 'https://wa.me/919685227036?text=' + encodeURIComponent(text);
      window.open(url, '_blank', 'noopener,noreferrer');
      showToast('Opening WhatsApp chat with Anmol Jaisinghani...');
    });
  }

  if (copyInquiryBtn) {
    copyInquiryBtn.addEventListener('click', function () {
      const text = buildInquiryText();
      if (!text) return;
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(text).then(function () {
          showToast('Inquiry copied to clipboard!');
        }).catch(function () {
          fallbackCopy(text);
        });
      } else {
        fallbackCopy(text);
      }
    });
  }

  function fallbackCopy(text) {
    const ta = document.createElement('textarea');
    ta.value = text;
    ta.style.position = 'fixed';
    ta.style.opacity = '0';
    document.body.appendChild(ta);
    ta.select();
    try {
      document.execCommand('copy');
      showToast('Inquiry copied to clipboard!');
    } catch (err) {
      showToast('Could not copy automatically. Please copy manually.');
    }
    document.body.removeChild(ta);
  }

  // Copy Phone Number buttons
  const copyPhoneBtns = document.querySelectorAll('[data-copy-phone]');
  copyPhoneBtns.forEach(function (btn) {
    btn.addEventListener('click', function () {
      const num = btn.getAttribute('data-copy-phone') || '+91 96852 27036';
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(num).then(function () {
          showToast('Phone number copied: ' + num);
        }).catch(function () {
          fallbackCopy(num);
        });
      } else {
        fallbackCopy(num);
      }
    });
  });
})();
