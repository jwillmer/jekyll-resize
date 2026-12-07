require "digest"
require "mini_magick"

module Jekyll
  module Resize
    CACHE_DIR = "cache/resize/"
    HASH_LENGTH = 32
    # A geometry that ends with "#" (e.g. "1200x630#") asks for exactly that size:
    # the image is resized to fill it and the overflow is cropped off around the centre.
    CROP_FLAG = "#"
    CROP_GEOMETRY = /\A(\d+x\d+)#\z/

    # Generate output image filename.
    def _dest_filename(src_path, dest_dir, resize_option, imageFormat)
      base_name = File.basename(src_path, File.extname(src_path))
      options_slug = resize_option.gsub(/[^\da-z]+/i, "")
      # "#" is dropped by the line above, so name the cropped result apart from the
      # plain "1200x630" one. No valid geometry contains letters other than "x".
      options_slug += "crop" if _crop?(resize_option)
      ext = imageFormat && !imageFormat.empty? ? ".#{imageFormat}" : File.extname(src_path)

      "#{base_name}_#{options_slug}#{ext}"
    end

    # Whether the geometry asks for an exact size (resize to fill, then crop).
    def _crop?(resize_option)
      resize_option.end_with?(CROP_FLAG)
    end

    # The "WIDTHxHEIGHT" part of an exact-size geometry such as "1200x630#".
    def _crop_size(resize_option)
      match = CROP_GEOMETRY.match(resize_option)
      raise "Exact-size geometry must be WIDTHxHEIGHT# (e.g. '1200x630#') - got: '#{resize_option}'" unless match

      match[1]
    end

    # Build the path strings.
    def _paths(repo_base, img_path, resize_option, imageFormat)
      src_path = File.join(repo_base, img_path)
      raise "Image at #{src_path} is not readable" unless File.readable?(src_path)

      dest_dir = File.join(repo_base, CACHE_DIR)

      dest_filename = _dest_filename(src_path, dest_dir, resize_option, imageFormat)

      dest_path = File.join(dest_dir, dest_filename)
      dest_path_rel = File.join(CACHE_DIR, dest_filename)

      return src_path, dest_path, dest_dir, dest_filename, dest_path_rel
    end

    # Determine whether the image needs to be written.
    def _must_create?(src_path, dest_path)
      !File.exist?(dest_path) || File.mtime(dest_path) <= File.mtime(src_path)
    end

    # Read, process, and write out as new image.
    def _process_img(src_path, dest_path, resize_option, imageFormat = nil, imageQuality = nil)
      image = MiniMagick::Image.open(src_path)

      image.auto_orient
      if _crop?(resize_option)
        size = _crop_size(resize_option)
        # One command: gravity only applies to an extent in the same call.
        image.combine_options do |c|
          c.resize "#{size}^"
          c.gravity "center"
          c.extent size
          c.repage.+
        end
      else
        image.resize resize_option
      end
      image.strip
      
      if imageFormat.is_a?(String) && !imageFormat.empty?
        image.format(imageFormat)
      end
  
      if imageQuality.is_a?(Integer) && imageQuality.between?(1, 100)
        image.quality(imageQuality.to_s)
      end

      image.write dest_path
    end

    # Liquid tag entry-point.
    #
    # param source: e.g. "my-image.jpg"
    # param options: e.g. "800x800>", "800x800>,webp,80" or "1200x630#,jpg,85" (exact size, cropped)
    #
    # return dest_path_rel: Relative path for output file.
    def resize(source, options)
      raise "`source` must be a string - got: #{source.class}" unless source.is_a? String
      raise "`source` may not be empty" unless source.length > 0
      raise "`options` must be a string - got: #{options.class}" unless options.is_a? String
      raise "`options` may not be empty" unless options.length > 0

      site = @context.registers[:site]

      # Split the options string into individual components
      options_array = options.split(',')
      resize_option = options_array[0] # Always present
      imageFormat = options_array[1] # Optional
      imageQuality = options_array[2] ? options_array[2].to_i : nil # Optional

      src_path, dest_path, dest_dir, dest_filename, dest_path_rel = _paths(site.source, source, resize_option, imageFormat)

      FileUtils.mkdir_p(dest_dir)

      if _must_create?(src_path, dest_path)
        puts "Resizing '#{source}' to '#{dest_path_rel}' - using resize option: '#{resize_option}'#{", format: #{imageFormat}" if imageFormat}#{", quality: #{imageQuality}" if imageQuality}"

        _process_img(src_path, dest_path, resize_option, imageFormat, imageQuality)

        site.static_files << Jekyll::StaticFile.new(site, site.source, CACHE_DIR, dest_filename)
      end

      File.join(site.baseurl, dest_path_rel)
    end
  end
end

Liquid::Template.register_filter(Jekyll::Resize)
