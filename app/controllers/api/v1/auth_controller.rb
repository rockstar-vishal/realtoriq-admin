# frozen_string_literal: true

module Api
  module V1
    # Sign-in. No passwords. A pending firm cannot sign in; ops activate it.
    class AuthController < BaseController
      # Two buckets, both read from config on each request. See application.rb.
      # An unknown mobile still counts against the IP. The per-user lockout
      # after three wrong codes is separate and stays on verify.
      before_action :enforce_otp_limits, only: :request_code

      def request_code
        user = User.find_for_sign_in(mobile: params[:mobile])

        # The design's "This number isn't registered" wall. Said plainly because
        # there is no self-signup — a stranger learning that a number is not
        # registered gains nothing they can act on.
        return render_error("not_registered", Onboarding::NOT_REGISTERED, status: :not_found) if user.nil?

        return render_error("account_disabled", "This account has been disabled.", status: :forbidden) if user.disabled?

        # Before any code is issued. A pending firm is not a workspace yet.
        if user.firm.pending?
          return render_error("account_unapproved", Onboarding::UNAPPROVED, status: :forbidden)
        end

        review_login = Auth::ReviewLogin.applies_to?(user)
        field_demo = Auth::FieldDemo.applies_to?(user)

        # Those codes are known to the people holding the phone, so a lockout
        # only locks the demo out. Everyone else still stops after three wrong codes.
        if !review_login && !field_demo && user.locked_out?
          return render_error("otp_locked", "Too many incorrect codes. Try again in 30 minutes.",
                              status: :too_many_requests,
                              details: { retry_after: user.otp_locked_until })
        end

        fixed_code = if review_login
          Auth::ReviewLogin::CODE
        elsif field_demo
          Auth::FieldDemo::CODE
        end
        record, code = OneTimeCode.issue!(
          purpose: "login", destination: user.mobile, user:, ip: request.remote_ip,
          code: fixed_code
        )

        if review_login
          Rails.logger.info("[auth] review demo code issued")
        elsif field_demo
          Rails.logger.info("[auth] field demo code issued")
        else
          Notifications::Deliverer.current.deliver_code(
            transport: :sms, destination: user.mobile, code:, purpose: "login"
          )
        end

        render json: {
          request_id: record.id,
          sent_to: Phone.mask(user.mobile),
          expires_in: (record.expires_at - Time.current).to_i,
          attempts_allowed: User::MAX_FAILED_OTP_ATTEMPTS
        }, status: :ok
      rescue Notifications::Deliverer::DeliveryError
        render_error("delivery_failed", "Couldn't send the code right now. Try again shortly.",
                     status: :service_unavailable)
      end

      def verify
        record = OneTimeCode.login.find_by(id: params.require(:request_id))
        return render_error("invalid_code", "That code has expired. Request a new one.", status: :unauthorized) if record.nil?

        user = record.user
        review_login = Auth::ReviewLogin.applies_to?(user)
        field_demo = Auth::FieldDemo.applies_to?(user)
        if !review_login && !field_demo && user.locked_out?
          return render_error("otp_locked", "Too many incorrect codes. Try again in 30 minutes.", status: :too_many_requests)
        end

        unless record.verify(params.require(:code))
          user.register_failed_otp_attempt! unless review_login || field_demo
          return render_error("invalid_code", "That code isn't right.", status: :unauthorized,
                              details: { attempts_left: [ User::MAX_FAILED_OTP_ATTEMPTS - user.failed_otp_attempts, 0 ].max })
        end

        # State checks come after the code is proven, so an unauthenticated
        # caller can't probe which firms are suspended.
        if user.firm.pending?
          return render_error("account_unapproved", Onboarding::UNAPPROVED, status: :forbidden)
        end

        if user.firm.suspended?
          payload = user.firm.account_suspended_payload(
            manual_message: "This account is suspended. Contact your RM."
          )
          return render_error("account_suspended", payload[:message], status: :forbidden, details: payload[:details])
        end

        user.clear_otp_lockout!

        session, refresh_token = AuthSession.start!(
          user:, device: device_params, ip: request.remote_ip, user_agent: request.user_agent
        )

        user.update_column(:last_seen_at, Time.current)
        metadata = { device: device_params[:device_name] }
        metadata[:review_login] = true if review_login
        metadata[:field_demo] = true if field_demo
        AuditEvent.record!(subject: user, firm: user.firm, actor: user, action: "user.signed_in", metadata:)

        render json: token_payload(user, session, refresh_token), status: :ok
      end

      def refresh
        token = params.require(:refresh_token)
        digest = AuthSession.digest(token)
        session = AuthSession.across_firms.live.find_by(refresh_token_digest: digest)

        return render_error("unauthorized", "Sign in again.", status: :unauthorized) if session.nil?

        user = session.user
        return render_error("account_disabled", "This account has been disabled.", status: :forbidden) if user.disabled?
        return render_error("account_unapproved", Onboarding::UNAPPROVED, status: :forbidden) if user.firm.pending?
        if user.firm.suspended?
          payload = user.firm.account_suspended_payload(manual_message: "This account is suspended.")
          return render_error("account_suspended", payload[:message], status: :forbidden, details: payload[:details])
        end

        rotated = session.rotate_if_matches!(digest)
        return render_error("unauthorized", "Sign in again.", status: :unauthorized) if rotated.nil?

        render json: token_payload(user, session, rotated), status: :ok
      end

      def sign_out
        token = params[:refresh_token]
        session = token.present? &&
          AuthSession.across_firms.live.find_by(refresh_token_digest: AuthSession.digest(token))

        session.revoke!("signed_out") if session

        # Always 204: whether that token was live is not something an
        # unauthenticated caller needs told.
        head :no_content
      end

      private

      def enforce_otp_limits
        mobile = Phone.normalise(params[:mobile])
        limited = mobile.present? && otp_bucket_full?("mobile", mobile, Rails.configuration.x.otp_mobile_limit, 15.minutes)
        limited = true if otp_bucket_full?("ip", request.remote_ip.to_s, Rails.configuration.x.otp_ip_limit, 5.minutes)
        return unless limited

        render_error("rate_limited", "Too many attempts. Try again shortly.", status: :too_many_requests)
      end

      def otp_bucket_full?(name, identity, limit, within)
        count = Rails.cache.increment("rate-limit/otp/#{name}/#{identity}", 1, expires_in: within)
        count.present? && count > limit
      end

      # `device` is optional and advisory, so anything unusable is simply ignored.
      #
      # It used to be `params.fetch(:device, {}).permit(...)`, which raises
      # NoMethodError on a String or Array — a client sending
      # `"device": "iPhone 15"` got a 500. That was worse than it looks: this
      # runs *after* the code has been verified and consumed, so the sign-in
      # code was already burned, the retry returned invalid_code, and three
      # retries locked the account for thirty minutes. On an unauthenticated
      # endpoint.
      def device_params
        raw = params[:device]
        return {} unless raw.respond_to?(:permit)

        raw.permit(:device_id, :device_name, :platform, :app_version).to_h.symbolize_keys
      rescue ActionController::UnpermittedParameters
        {}
      end

      def token_payload(user, session, refresh_token)
        subscription = user.firm.current_subscription

        {
          access_token: ApiAuth::Jwt.encode_access(user:, session:),
          refresh_token:,
          expires_in: ApiAuth::Jwt::ACCESS_TTL.to_i,
          user: {
            id: user.id, name: user.name, email: user.email,
            mobile: user.mobile, role: user.role
          },
          firm: {
            id: user.firm.id, name: user.firm.name, code: user.firm.code,
            status: user.firm.status
          },
          subscription: subscription && {
            plan: subscription.plan.name,
            status: subscription.status,
            entitled: subscription.entitled?,
            renews_on: subscription.current_period_end
          }
        }
      end
    end
  end
end
