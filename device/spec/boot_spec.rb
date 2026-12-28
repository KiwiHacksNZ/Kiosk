# frozen_string_literal: true

require "open3"
require "rbconfig"
require "tmpdir"

RSpec.describe "Starting up" do
  agent = File.expand_path("../agent", __dir__)
  # As a kiosk runs them: without gems, or what Bundler sets up for these specs.
  # Whichever Ruby this is, because the system's may be missing or another version.
  clean = { "RUBYOPT" => nil, "RUBYLIB" => nil }
  ruby = [ RbConfig.ruby, "--disable=gems" ]

  # Just enough of a driver: a header, two sections and the table that lists them.
  def driver(*names)
    text = "\0#{names.join("\0")}\0.names\0".b
    sections = [ *names, ".names" ].map { |name| [ text.index("\0#{name}\0") + 1, 3, 0, 0, 64, text.bytesize, 0, 0, 1, 0 ].pack("L<2Q<4L<2Q<2") }
    header = "\x7FELF\x02\x01".b.ljust(0x28, "\0") + [ 64 + text.bytesize ].pack("Q<")
    header = header.ljust(0x3A, "\0") + [ 64, sections.size, sections.size - 1 ].pack("S<3")
    header + text + sections.join
  end

  define_method(:quicken) { |data| Open3.capture3(clean, *ruby, "#{agent}/bin/kiosk-quick-driver", stdin_data: data, binmode: true) }

  it "empties only the list of places to trace, and takes the signature off" do
    plain = driver(".text", "__mcount_loc", ".rela__mcount_loc")
    signed = "#{plain}SIGNATURE".b + [ 0, 0, 0, 0, 0, 0, 0, 0, 9 ].pack("C8N") + "~Module signature appended~\n"
    output, _, status = quicken(signed)
    expect(status).to be_success
    expect(output.bytesize).to eq plain.bytesize
    sizes = 4.times.map { |index| output[-(4 - index) * 64 + 0x20, 8].unpack1("Q<") }
    expect(sizes.map(&:zero?)).to eq [ false, true, true, false ]
  end

  it "leaves the driver to Debian's copy when it is not as expected" do
    [ "not a driver", driver(".text") ].each do |data|
      output, _, status = quicken(data)
      expect(status).not_to be_success
      expect(output).to be_empty
    end
  end

  it "saves the picture decoded for the kernel's first program" do
    Dir.mktmpdir do |folder|
      system(clean, *ruby, "#{agent}/bin/kiosk-splash", "--export", folder, exception: true)
      width, height = File.read("#{folder}/booting.size").split.map(&:to_i)
      picture = File.binread("#{folder}/booting.raw")
      expect(picture.bytesize).to eq width * height * 4
      expect(picture[0, 4].bytes).to eq [ 0xe2, 0xe6, 0xea, 255 ]
    end
  end
end
