# frozen_string_literal: true

require "set"

module Kiosk
  # Decides which key presses reach the browser.
  #
  # Works on physical key positions, for the US layout that the kiosk uses.
  class KeyFilter
    MODIFIERS = { 29 => "Ctrl", 97 => "Ctrl", 56 => "Alt", 100 => "Alt", 42 => "Shift", 54 => "Shift", 125 => "Meta", 126 => "Meta" }.freeze
    KEYS = {
      "Esc" => 1, "Tab" => 15, "Enter" => 28, "Space" => 57, "Backspace" => 14, "Delete" => 111, "Insert" => 110,
      "Home" => 102, "End" => 107, "PageUp" => 104, "PageDown" => 109, "Up" => 103, "Down" => 108, "Left" => 105, "Right" => 106,
      "Minus" => 12, "Plus" => 13,
      **"1234567890".chars.each_with_index.to_h { |key, index| [ key, 2 + index ] },
      **"QWERTYUIOP".chars.each_with_index.to_h { |key, index| [ key, 16 + index ] },
      **"ASDFGHJKL".chars.each_with_index.to_h { |key, index| [ key, 30 + index ] },
      **"ZXCVBNM".chars.each_with_index.to_h { |key, index| [ key, 44 + index ] },
      **(1..10).to_h { |number| [ "F#{number}", 58 + number ] }, "F11" => 87, "F12" => 88
    }.freeze
    # An ordinary keyboard. Leaves out the power key, and the special keys above
    # this range, some of which close or open windows all by themselves.
    ORDINARY = Set.new((1..127).to_a - [ 116 ]).freeze
    # Until the dashboard has said otherwise.
    DEFAULT = %w[Ctrl+W Ctrl+Shift+W Ctrl+F4 Alt+F4 Ctrl+Q Ctrl+Shift+Q].freeze

    def initialize
      @held = Hash.new { |held, source| held[source] = Set.new }
      @sent = Set.new
      self.blocked = DEFAULT
    end

    def blocked=(shortcuts)
      @blocked = shortcuts.filter_map do |shortcut|
        *modifiers, key = shortcut.split("+")
        [ modifiers.to_set, KEYS[key] ] if KEYS.key?(key)
      end.to_set
    end

    # Takes one key going down or up on one keyboard. Returns what to pass on.
    def handle(source, code, down)
      return [] unless ORDINARY.include?(code)

      down ? @held[source] << code : @held[source].delete(code)
      return release(still_held?(code) ? [] : [ code ]) unless down
      return [] if @sent.include?(code)

      if MODIFIERS.key?(code)
        # A held key repeats, so W and then Ctrl would become Ctrl+W.
        changes = release(@sent.select { |other| blocked?(other, modifiers | [ MODIFIERS[code] ]) })
        press(code, changes)
      else
        blocked?(code, modifiers) ? [] : press(code, [])
      end
    end

    # For a keyboard that was unplugged or switched off with keys held down.
    def forget(source)
      codes = @held.delete(source).to_a
      release(codes.reject { |code| still_held?(code) })
    end

    private

    # The same key can be down on two keyboards at once.
    def still_held?(code) = @held.values.any? { |held| held.include?(code) }

    def press(code, changes)
      @sent << code
      changes << [ code, 1 ]
    end

    def release(codes)
      codes.select { |code| @sent.delete?(code) }.map { |code| [ code, 0 ] }
    end

    def modifiers = @sent.filter_map { |code| MODIFIERS[code] }.to_set

    def blocked?(code, modifiers) = @blocked.include?([ modifiers, code ])
  end
end
