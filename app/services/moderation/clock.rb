# frozen_string_literal: true

module Moderation
  # Every time a broker or ops sees is IST. Subjects cannot carry a newline.
  module Clock
    ZONE = "Asia/Kolkata"

    module_function

    def zone
      Time.find_zone!(ZONE)
    end

    def stamp(time)
      time.in_time_zone(zone).strftime("%-d %b %Y, %-l:%M %p")
    end

    def date(time)
      time.in_time_zone(zone).strftime("%-d %b %Y")
    end

    def day(time)
      time.in_time_zone(zone).strftime("%-d %b")
    end

    def time_of_day(time)
      time.in_time_zone(zone).strftime("%-l:%M %p")
    end

    def subject(text)
      text.to_s.gsub(/[\r\n]+/, " ").gsub(/[[:space:]]+/, " ").strip
    end
  end
end
