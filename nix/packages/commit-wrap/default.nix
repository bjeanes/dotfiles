{ pkgs, ... }:
pkgs.writers.writeRubyBin "commit-wrap" { } (builtins.readFile ./commit-wrap.rb)
