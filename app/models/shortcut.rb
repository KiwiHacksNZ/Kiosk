# Names of key combinations, written the way people do: Ctrl+Shift+W. The kiosk
# turns them into physical keys in device/agent/lib/kiosk/key_filter.rb.
module Shortcut
  MODIFIERS = { "ctrl" => "Ctrl", "control" => "Ctrl", "alt" => "Alt", "shift" => "Shift", "meta" => "Meta", "super" => "Meta", "win" => "Meta" }.freeze
  KEYS = [ *"A".."Z", *"0".."9", *(1..12).map { |number| "F#{number}" }, *%w[Esc Tab Enter Space Backspace Delete Insert Home End
    PageUp PageDown Up Down Left Right Minus Plus] ].index_by(&:downcase).merge("escape" => "Esc", "del" => "Delete").freeze

  # Closing the window, opening others, and the browser's own tools.
  DEFAULTS = %w[Ctrl+W Ctrl+Shift+W Ctrl+F4 Alt+F4 Ctrl+Q Ctrl+Shift+Q Ctrl+T Ctrl+Shift+T Ctrl+N Ctrl+Shift+N
    Shift+Esc F11 F12 Ctrl+Shift+I Ctrl+Shift+J Ctrl+Shift+C Ctrl+U Ctrl+O Ctrl+P Ctrl+S].freeze

  # The same combination always comes out spelled the same way, or nil.
  def self.normalize(text)
    *modifiers, key = text.to_s.downcase.split("+").map(&:strip)
    modifiers = modifiers.map { |name| MODIFIERS[name] or return }
    [ *%w[Ctrl Alt Shift Meta].select { |name| name.in?(modifiers) }, KEYS[key] || return ].join("+")
  end
end
