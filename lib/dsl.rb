#!/usr/bin/env ruby

require 'pathname'

module Configurable
  def self.with(*attrs)
    not_provided = Object.new

    Module.new do
      attrs.each do |attr|
        define_method attr do |value = not_provided|
          if value === not_provided
            instance_variable_set("@#{attr}", true)
          else
            instance_variable_set("@#{attr}", value)
          end
        end
      end

      attr_writer *attrs
      def configure(&block)
         self.instance_eval(&block)
      end
    end
  end
end


module Cfg
  def self.directory(path, &block)
    dir = Objects::CfgDirectory.new(path)
    dir.configure(&block)
    dir.apply
  end

  def self.file(permissions, src: nil, dst: nil, dir: false, diff: true)
    dst = dst || "#{HOME}/#{src}"

    file = Objects::CfgFile.new(dst, dir)
    file.install(permissions, src, diff)
  end

  def self.git_directory(dir, repos)
    git_directory = Objects::GitDirectory.new(dir, repos)
    git_directory.sync()
  end
end


module Objects
  class FilesystemResource
    include FileUtils

    def initialize(path)
      @path = path
    end

    def exist?()
      File.exist?(@path)
    end
  end

  class CfgDirectory < FilesystemResource
    include Configurable.with(:purge, :ignore, :source, :exclude)
    def initialize(path)
      super(path)
      @purge = false
      @ignore = []
      @exclude = []
    end

    def apply()
      shouldUpdate = true
      if @purge && exist?() then
        sh "find '#{@path}' -type f "+
          @ignore.map {|p| "! -name '#{p}'"}.join(' ') +
          " -delete"
      end

      if !@purge && exist?() then
        shouldUpdate = Utils.does_differ @source, @path
        shouldUpdate = Utils.confirm if shouldUpdate
      end
      if shouldUpdate
        sh "install -m 755 -d '#{@path}'"
        if @exclude.empty?
          sh "cp -Trf #{@source} '#{@path}'"
        else
          require 'shellwords'
          exclusions = @exclude.map { |pattern| "--exclude=#{Shellwords.escape(pattern)}" }.join(' ')
          # Use tar to stream the directory to its destination, excluding files as the archive is created.
          command = "tar -C #{Shellwords.escape(@source)} #{exclusions} -cf - . | tar -C #{Shellwords.escape(@path)} -xf -"
          sh "bash -o pipefail -c #{Shellwords.escape(command)}"
        end
      end
    end
  end

  class CfgFile < FilesystemResource
    def initialize(path, dir)
      super(path)
      @dir = dir
    end

    def install(permissions, src, diff)
      shouldUpdate = true
      if diff && exist?() then
        shouldUpdate = Utils.does_differ src, @path
        shouldUpdate = Utils.confirm if shouldUpdate
      end
      if shouldUpdate then
        if @dir then
          sh "install -pm #{permissions} -d -- #{@path}"
        else
          sh "install -pm #{permissions} -- #{src} #{@path}"
        end
      end
    end
  end

  class GitDirectory < FilesystemResource
    def initialize(dir, repos)
      super(dir)
      @repos = repos
    end

    def sync()
      path = Pathname.new(@path)
      puts "Updating git folder '#{path}'"
      FileUtils.mkdir_p path unless exist?

      allowed_dirs = @repos.keys.map { |k| k.to_s }
      to_delete = path.children.select { |name|
        !allowed_dirs.include?(name.basename.to_s)
      }
      if !to_delete.empty?
        puts "-" * 20
        puts "Cleaning up, allowed dirs: " + allowed_dirs.join(", ")
      end
      to_delete.each do |name|
        sh "rm -rf #{path + name}"
      end

      puts "-" * 20
      @repos.each do |name, url|
        puts "- checking #{name}"
        Utils.git url, path + name.to_s
      end
      puts
    end
  end
end

module Utils
  def self.interactive()
    $stdout.tty?
  end

  def self.does_differ(src, dst)
      out = `git diff --no-index --color --exit-code "#{dst}" "#{src}"`
      differs = $?.exitstatus == 1
      puts out if differs
      differs
  end

  def self.confirm(text = "Apply Changes?")
    if Utils.interactive
      print "#{text} (Y/n): "
      answer = STDIN.gets.chomp
      answer == "" || answer == "y"
    else
      true
    end
  end

  def self.git(url, location)
      if File.directory?(location + ".git")
          puts "trying to update via git pull"
          FileUtils.cd location do
              puts `git pull`
          end
      else
          puts `git clone --depth 1 #{url} #{location}`
      end
  end
end
