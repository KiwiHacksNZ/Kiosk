require "rubygems/package"

# Everything a machine downloads to become a kiosk, built from device/.
module DeviceBundle
  ROOT = Rails.root.join("device")

  module_function

  def files
    ROOT.glob("agent/**/*").select(&:file?).sort
  end

  # Changes whenever the contents do. Devices report the one they are running,
  # which is how the dashboard knows which kiosks are out of date.
  def version
    return compute_version if Rails.env.development?

    @version ||= compute_version
  end

  def compute_version
    files.reduce(Digest::SHA256.new) { |digest, file| digest << file.relative_path_from(ROOT).to_s << file.binread }.hexdigest.first(12)
  end

  def install_script(app_url)
    ROOT.join("install.sh").read.gsub("__KIOSK_SERVER__") { app_url }
  end

  def tarball
    output = StringIO.new("".b)
    gzip = Zlib::GzipWriter.new(output)
    gzip.mtime = 1
    Gem::Package::TarWriter.new(gzip) do |tar|
      files.each do |file|
        content = file.binread
        tar.add_file_simple(file.relative_path_from(ROOT.join("agent")).to_s, file.executable? ? 0o755 : 0o644, content.bytesize) { |io| io.write(content) }
      end
      tar.add_file_simple("VERSION", 0o644, version.bytesize) { |io| io.write(version) }
    end
    gzip.finish
    output.string
  end
end
