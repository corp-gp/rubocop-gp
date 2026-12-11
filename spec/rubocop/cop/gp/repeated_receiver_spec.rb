# frozen_string_literal: true

require "spec_helper"

RSpec.describe RuboCop::Cop::Gp::RepeatedReceiver, :config do
  context "with Ruby 3.4", :ruby34 do
    it "registers and corrects `||` with `it`" do
      expect_offense(<<~RUBY)
        feedback.communication_type.repeat_call_type? || feedback.communication_type.ozon_confirm?
        ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `feedback.communication_type` once with `then`.
      RUBY

      expect_correction(<<~RUBY)
        feedback.communication_type.then { it.repeat_call_type? || it.ozon_confirm? }
      RUBY
    end

    it "registers and corrects a chain of `&&`" do
      expect_offense(<<~RUBY)
        order.user.admin? && order.user.active? && order.user.confirmed?
        ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `order.user` once with `then`.
      RUBY

      expect_correction(<<~RUBY)
        order.user.then { it.admin? && it.active? && it.confirmed? }
      RUBY
    end

    it "corrects nested `it` blocks" do
      expect_offense(<<~RUBY)
        orders.select { it.user.admin? || it.user.manager? }
                        ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `it.user` once with `then`.
      RUBY

      expect_correction(<<~RUBY)
        orders.select { it.user.then { it.admin? || it.manager? } }
      RUBY
    end

    it "corrects only the run of operands that share a receiver" do
      expect_offense(<<~RUBY)
        draft? || feedback.type.call? || feedback.type.chat? || feedback.other?
                  ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `feedback.type` once with `then`.
      RUBY

      expect_correction(<<~RUBY)
        draft? || feedback.type.then { it.call? || it.chat? } || feedback.other?
      RUBY
    end
  end

  context "with Ruby 3.1", :ruby31 do
    it "registers and corrects with `_1`" do
      expect_offense(<<~RUBY)
        feedback.communication_type.repeat_call_type? || feedback.communication_type.ozon_confirm?
        ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `feedback.communication_type` once with `then`.
      RUBY

      expect_correction(<<~RUBY)
        feedback.communication_type.then { _1.repeat_call_type? || _1.ozon_confirm? }
      RUBY
    end

    it "does not correct inside a block with numbered parameters" do
      expect_offense(<<~RUBY)
        orders.select { _1.user.admin? || _1.user.manager? }
                        ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `_1.user` once with `then`.
      RUBY

      expect_no_corrections
    end
  end

  it "keeps safe navigation, keyword operators and line breaks" do
    expect_offense(<<~RUBY)
      a.b&.x? or
      ^^^^^^^^^^ Evaluate the repeated receiver `a.b` once with `then`.
        a.b&.y?
    RUBY

    expect_correction(<<~RUBY)
      a.b.then { _1&.x? or
        _1&.y? }
    RUBY
  end

  it "handles `&&` inside `||` separately" do
    expect_offense(<<~RUBY)
      x.y.a? || (x.y.b? && x.y.c?)
                 ^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `x.y` once with `then`.
    RUBY

    expect_correction(<<~RUBY)
      x.y.a? || (x.y.then { _1.b? && _1.c? })
    RUBY
  end

  it "does not register an offense for a plain variable receiver" do
    expect_no_offenses(<<~RUBY)
      user.admin? || user.manager?
    RUBY
  end

  it "does not register an offense for a receiverless call receiver" do
    expect_no_offenses(<<~RUBY)
      communication_type.call? || communication_type.chat?
    RUBY
  end

  it "does not register an offense for different receivers" do
    expect_no_offenses(<<~RUBY)
      order.user.admin? || order.owner.admin?
    RUBY
  end

  it "does not register an offense when operands have arguments" do
    expect_no_offenses(<<~RUBY)
      order.user.role?(:admin) || order.user.role?(:manager)
    RUBY
  end

  it "does not register an offense for operators" do
    expect_no_offenses(<<~RUBY)
      !order.user.admin? || !order.user.manager?
    RUBY
  end

  it "does not register an offense for a single operand" do
    expect_no_offenses(<<~RUBY)
      order.user.admin? || order.owner?
    RUBY
  end
end
