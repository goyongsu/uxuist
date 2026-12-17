(() => {
 const video = document.getElementById('demo-video');
 const img = document.getElementById('demo-image');
 const toggle = document.getElementById('demo-toggle');
 if (video && img && toggle) {
   const reduce = matchMedia('(prefers-reduced-motion: reduce)');
   let fallback = false, gifPlaying = false, requested = !reduce.matches;
   const sync = () => {
     const playing = fallback ? gifPlaying : !video.paused && !video.ended;
     toggle.textContent = playing ? 'Пауза' : 'Воспроизвести';
     toggle.setAttribute('aria-pressed', String(playing));
   };
   const useGif = () => {
     if (fallback) return;
     fallback = true;
     video.pause(); video.hidden = true;
     img.hidden = false;
     gifPlaying = requested;
     img.src = gifPlaying ? img.dataset.motion : img.dataset.still;
     sync();
   };
   const play = () => {
     requested = true;
     if (fallback) { gifPlaying = true; img.src = img.dataset.motion; sync(); return; }
     video.muted = true;
     const promise = video.play();
     if (promise) promise.catch(err => {
       if (requested && err.name !== 'AbortError') useGif();
     });
   };
   const pause = () => {
     requested = false;
     if (fallback) { gifPlaying = false; img.src = img.dataset.still; }
     else { video.autoplay = false; video.pause(); }
     sync();
   };
   video.defaultMuted = true;
   video.muted = true;
   video.addEventListener('play', sync);
   video.addEventListener('pause', sync);
   video.addEventListener('ended', sync);
   video.addEventListener('error', useGif);
   toggle.addEventListener('click', () => {
     if (fallback ? gifPlaying : !video.paused) pause(); else play();
   });
   const motionChanged = e => { if (e.matches) pause(); else play(); };
   if (reduce.addEventListener) reduce.addEventListener('change', motionChanged);
   else if (reduce.addListener) reduce.addListener(motionChanged);
   toggle.hidden = false;
   if (reduce.matches) pause(); else if (video.error) useGif(); else play();
   sync();
 }
 document.querySelectorAll('.copy').forEach(btn=>btn.addEventListener('click',async()=>{const value=btn.parentElement.querySelector('code').textContent;try{await navigator.clipboard.writeText(value);btn.textContent='Скопировано';setTimeout(()=>btn.textContent='Копировать',1600)}catch{const range=document.createRange();range.selectNodeContents(btn.parentElement.querySelector('code'));const selection=window.getSelection();selection.removeAllRanges();selection.addRange(range);btn.textContent='Выделено';}}));
})();
