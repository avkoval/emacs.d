;; Face overrides for the `sanityinc-tomorrow-eighties' theme, see `my-theme-overrides-mode'.
;; Palette: background #2d2d2d, current-line #393939, selection #515151,
;; foreground #cccccc, comment #999999, yellow #ffcc66, red #f2777a.
((tab-line ((t (:background "#1f1f1f" :foreground "#999999" :height 0.95))))
 (tab-line-close-highlight ((t (:foreground "#f2777a"))))
 (tab-line-highlight ((t (:background "#515151" :foreground "#ffcc66"
                          :box (:line-width (1 . 3) :style flat-button)))))
 (tab-line-tab ((t (:inherit tab-line :background "#515151" :foreground "#cccccc"
                    :inverse-video nil :box (:line-width (1 . 3) :style flat-button)))))
 (tab-line-tab-current ((t (:inherit tab-line-tab :background "#ffcc66" :foreground "#2d2d2d"
                            :weight bold))))
 (tab-line-tab-inactive ((t (:inherit tab-line-tab :background "#393939" :foreground "#999999"))))
 (tab-line-tab-inactive-alternate ((t (:inherit tab-line-tab-inactive :background "#333333"))))
 (tab-line-tab-modified ((t (:slant italic))))
 (tab-line-active ((t (:inherit tab-line))))
 (tab-line-inactive ((t (:inherit tab-line)))))
