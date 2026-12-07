    (function() {
      // Turbo executes body scripts on every visit; bind document hooks once.
      if (window.__suelogShopCardSlidersBound) return;
      window.__suelogShopCardSlidersBound = true;
      function bindShopCardSlider() {
        document.querySelectorAll("[data-shop-card-slider]").forEach(function(slider) {
if (slider.dataset.loopBound === "1") return;
slider.dataset.loopBound = "1"; // Turbo戻り対策

          if (slider.dataset.cloned === "1") return;
          slider.dataset.cloned = "1";

          var originalItems = Array.from(slider.children);
          if (originalItems.length <= 1) return;

          var firstClone = originalItems[0].cloneNode(true);
          var lastClone = originalItems[originalItems.length - 1].cloneNode(true);

          firstClone.dataset.sliderClone = "true";
          lastClone.dataset.sliderClone = "true";

          slider.appendChild(firstClone);
          slider.insertBefore(lastClone, originalItems[0]);

          var slideWidth = slider.clientWidth || 1;

          requestAnimationFrame(function() {
            slider.scrollLeft = slideWidth;
          });

          var media = slider.closest(".shop-card__media");
          var dotsWrap = media ? media.querySelector(".shop-card__dots") : null;
          var dots = dotsWrap ? dotsWrap.querySelectorAll(".shop-card__dot") : [];

          var pointerStartX = 0;
          var pointerStartY = 0;
          var moved = false;
          var isJumping = false;

          function refreshSlideWidth() {
            slideWidth = slider.clientWidth || 1;
          }

          function realIndex() {
            refreshSlideWidth();

            var index = Math.round(slider.scrollLeft / slideWidth) - 1;

            if (index < 0) index = originalItems.length - 1;
            if (index >= originalItems.length) index = 0;

            return index;
          }

          function updateDots() {
            if (!dots.length) return;

            var index = realIndex();

            dots.forEach(function(dot, i) {
              dot.style.background = i === index
                ? "rgba(255,255,255,0.95)"
                : "rgba(255,255,255,0.5)";
              dot.style.transform = i === index ? "scale(1.15)" : "scale(1)";
            });
          }

          function fixLoopPosition() {
            if (isJumping) return;

            refreshSlideWidth();

            var rawIndex = Math.round(slider.scrollLeft / slideWidth);

            if (rawIndex <= 0) {
              isJumping = true;
              slider.style.scrollBehavior = "auto";
              slider.scrollLeft = slideWidth * originalItems.length;
              slider.style.scrollBehavior = "";
              isJumping = false;
            } else if (rawIndex >= originalItems.length + 1) {
              isJumping = true;
              slider.style.scrollBehavior = "auto";
              slider.scrollLeft = slideWidth;
              slider.style.scrollBehavior = "";
              isJumping = false;
            }
          }

          slider.addEventListener("scroll", function() {
            window.clearTimeout(slider._loopTimer);

            slider._loopTimer = window.setTimeout(function() {
              fixLoopPosition();
              updateDots();
            }, 220);
          }, { passive: true });

          if ("onscrollend" in window) {
            slider.addEventListener("scrollend", function() {
              window.clearTimeout(slider._loopTimer);
              fixLoopPosition();
              updateDots();
            }, { passive: true });
          }

          dots.forEach(function(dot, i) {
            dot.addEventListener("click", function(event) {
              event.preventDefault();
              event.stopPropagation();

              refreshSlideWidth();

              isJumping = true;

              slider.scrollTo({
                left: slideWidth * (i + 1),
                behavior: "smooth"
              });

              window.setTimeout(function() {
                isJumping = false;
                fixLoopPosition();
                updateDots();
              }, 260);
            });
          });

          slider.addEventListener("pointerdown", function(event) {
            pointerStartX = event.clientX;
            pointerStartY = event.clientY;
            moved = false;
          }, { passive: true });

          slider.addEventListener("pointermove", function(event) {
            if (Math.abs(event.clientX - pointerStartX) > 8 || Math.abs(event.clientY - pointerStartY) > 8) {
              moved = true;
            }
          }, { passive: true });

          slider.addEventListener("pointerup", function() {
            window.setTimeout(function() {
              fixLoopPosition();
              updateDots();
            }, 120);
          }, { passive: true });

          slider.addEventListener("click", function(event) {
            if (moved) return;

            var url = slider.dataset.shopUrl;
            if (url) {
              event.preventDefault();
              event.stopPropagation();
              window.location.href = url;
            }
          });

          var onResize = function() {
            refreshSlideWidth();
            slider.scrollLeft = slideWidth * (realIndex() + 1);
            updateDots();
          };
          window.addEventListener("resize", onResize);
          slider._disposeShopCardResize = function() {
            window.removeEventListener("resize", onResize);
            window.clearTimeout(slider._loopTimer);
          };

          updateDots();
        });
      }

      document.addEventListener("DOMContentLoaded", bindShopCardSlider);
      document.addEventListener("turbo:load", bindShopCardSlider);

      document.addEventListener("turbo:before-cache", function() {
        document.querySelectorAll("[data-shop-card-slider]").forEach(function(slider) {
          if (slider._disposeShopCardResize) slider._disposeShopCardResize();
          slider.querySelectorAll("[data-slider-clone='true']").forEach(function(clone) {
            clone.remove();
          });

          slider.removeAttribute("data-loop-bound");
          slider.removeAttribute("data-cloned");
          slider.scrollLeft = 0;
        });
      });
    })();
