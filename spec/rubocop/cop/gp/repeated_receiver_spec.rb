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

    it "does not register an offense inside a block with `it`" do
      expect_no_offenses(<<~RUBY)
        orders.select { it.user.admin? || it.user.manager? }
      RUBY
    end

    it "does not register an offense inside a block with numbered parameters" do
      expect_no_offenses(<<~RUBY)
        orders.select { _1.user.admin? || _1.user.manager? }
      RUBY
    end

    it "does not register an offense in a block nested in a block with `it`" do
      expect_no_offenses(<<~RUBY)
        orders.each { it.items.select { |item| item.a.b? || item.a.c? } }
      RUBY
    end

    it "registers and corrects inside a block with named parameters" do
      expect_offense(<<~RUBY)
        items.select { |item| -item.total.amount < 0 || item.total.amount > 10 }
                              ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `item.total.amount` once with `then`.
      RUBY

      expect_correction(<<~RUBY)
        items.select { |item| item.total.amount.then { -it < 0 || it > 10 } }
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

  context "with Ruby 3.4 and `it` moved into the block", :ruby34 do
    it "does not correct when a call argument calls the `it` method" do
      expect_offense(<<~RUBY)
        order.user.role?(it) || order.user.admin?
        ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `order.user` once with `then`.
      RUBY

      expect_no_corrections
    end

    it "does not correct when a comparison calls the `it` method" do
      expect_offense(<<~RUBY)
        order.total == it || order.total > it * 2
        ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `order.total` once with `then`.
      RUBY

      expect_no_corrections
    end

    it "does not correct when the file defines a local `it`" do
      expect_offense(<<~RUBY)
        it = 1
        a.b.x? || a.b.y?
        ^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `a.b` once with `then`.
      RUBY

      expect_no_corrections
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

    it "does not register an offense inside a block with numbered parameters" do
      expect_no_offenses(<<~RUBY)
        orders.select { _1.user.admin? || _1.user.manager? }
      RUBY
    end

    it "registers an offense in a block that calls the `it` method" do
      expect_offense(<<~RUBY)
        orders.select { it.user.admin? || it.user.manager? }
                        ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `it.user` once with `then`.
      RUBY

      expect_correction(<<~RUBY)
        orders.select { it.user.then { _1.admin? || _1.manager? } }
      RUBY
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

  it "wraps `&&` nested in `||` into one `then`" do
    expect_offense(<<~RUBY)
      x.y.a? || (x.y.b? && x.y.c?)
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `x.y` once with `then`.
    RUBY

    expect_correction(<<~RUBY)
      x.y.then { _1.a? || (_1.b? && _1.c?) }
    RUBY
  end

  it "wraps negations" do
    expect_offense(<<~RUBY)
      !order.user.admin? || !order.user.manager? || not(order.user.blocked?)
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `order.user` once with `then`.
    RUBY

    expect_correction(<<~RUBY)
      order.user.then { !_1.admin? || !_1.manager? || not(_1.blocked?) }
    RUBY
  end

  it "wraps a negated group" do
    expect_offense(<<~RUBY)
      !(a.b.x? && a.b.y?) || a.b.z?
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `a.b` once with `then`.
    RUBY

    expect_correction(<<~RUBY)
      a.b.then { !(_1.x? && _1.y?) || _1.z? }
    RUBY
  end

  it "wraps a parenthesized chain of the same operator" do
    expect_offense(<<~RUBY)
      (a.b.x? || a.b.y?) || a.b.z?
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `a.b` once with `then`.
    RUBY

    expect_correction(<<~RUBY)
      a.b.then { (_1.x? || _1.y?) || _1.z? }
    RUBY
  end

  it "falls back to the inner chain when the outer operand differs" do
    expect_offense(<<~RUBY)
      c.d.a? || (x.y.b? && x.y.c?)
                 ^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `x.y` once with `then`.
    RUBY

    expect_correction(<<~RUBY)
      c.d.a? || (x.y.then { _1.b? && _1.c? })
    RUBY
  end

  it "falls back to the inner chain when a group mixes receivers" do
    expect_offense(<<~RUBY)
      x.y.a? || (x.y.b? && c.d.e?) || (x.y.f? && x.y.g?)
                                       ^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `x.y` once with `then`.
    RUBY

    expect_correction(<<~RUBY)
      x.y.a? || (x.y.b? && c.d.e?) || (x.y.then { _1.f? && _1.g? })
    RUBY
  end

  it "does not register an offense for a single group" do
    expect_no_offenses(<<~RUBY)
      c.d.a? || !(x.y.b?) || e.f.g?
    RUBY
  end

  it "registers and corrects comparisons" do
    expect_offense(<<~RUBY)
      a.b.c == 1 || a.b.c == 2
      ^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `a.b.c` once with `then`.
    RUBY

    expect_correction(<<~RUBY)
      a.b.c.then { _1 == 1 || _1 == 2 }
    RUBY
  end

  it "registers and corrects all comparison operators mixed with calls" do
    expect_offense(<<~RUBY)
      a.b.c != 1 && a.b.c < x && a.b.c <= 3 && a.b.c > 0 && a.b.c >= 1 && a.b.c === 2 && !a.b.c.zero?
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `a.b.c` once with `then`.
    RUBY

    expect_correction(<<~RUBY)
      a.b.c.then { _1 != 1 && _1 < x && _1 <= 3 && _1 > 0 && _1 >= 1 && _1 === 2 && !_1.zero? }
    RUBY
  end

  it "registers and corrects comparisons on an index call" do
    expect_offense(<<~RUBY)
      params[:state] == "new" || params[:state] == "draft"
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `params[:state]` once with `then`.
    RUBY

    expect_correction(<<~RUBY)
      params[:state].then { _1 == "new" || _1 == "draft" }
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

  it "does not register an offense when only a bare root is shared" do
    expect_no_offenses(<<~RUBY)
      order.user.admin? || order.owner.admin?
    RUBY
  end

  it "registers and corrects index calls" do
    expect_offense(<<~RUBY)
      a.b[:x] || a.b[:y] || a.b&.[](:z)
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `a.b` once with `then`.
    RUBY

    expect_correction(<<~RUBY)
      a.b.then { _1[:x] || _1[:y] || _1&.[](:z) }
    RUBY
  end

  it "does not register an offense for index assignments" do
    expect_no_offenses(<<~RUBY)
      (a.b[:x] = 1) || (a.b[:y] = 2)
    RUBY
  end

  it "registers and corrects chains with a shared prefix" do
    expect_offense(<<~RUBY)
      order.user.profile.complete? || order.user.admin?
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `order.user` once with `then`.
    RUBY

    expect_correction(<<~RUBY)
      order.user.then { _1.profile.complete? || _1.admin? }
    RUBY
  end

  it "registers and corrects a shared prefix across calls and comparisons" do
    expect_offense(<<~RUBY)
      order.user.age > 18 || (order.user.admin? && !order.user.role.guest?)
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `order.user` once with `then`.
    RUBY

    expect_correction(<<~RUBY)
      order.user.then { _1.age > 18 || (_1.admin? && !_1.role.guest?) }
    RUBY
  end

  it "ends a run where the next operand would shorten the prefix" do
    expect_offense(<<~RUBY)
      x.y.a.p? || x.y.a.q? || x.y.b.r? || x.y.b.s?
      ^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `x.y.a` once with `then`.
                              ^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `x.y.b` once with `then`.
    RUBY

    expect_correction(<<~RUBY)
      x.y.a.then { _1.p? || _1.q? } || x.y.b.then { _1.r? || _1.s? }
    RUBY
  end

  it "takes the shorter prefix when the run starts with a group" do
    expect_offense(<<~RUBY)
      (a.b.c.x? && a.b.c.y?) || a.b.z?
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `a.b` once with `then`.
    RUBY

    expect_correction(<<~RUBY)
      a.b.then { (_1.c.x? && _1.c.y?) || _1.z? }
    RUBY
  end

  it "registers and corrects calls with arguments" do
    expect_offense(<<~RUBY)
      order.user.role?(:admin) || order.user.role?(:manager, scope: shop) || order.user.can?(*perms, &:ok?)
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `order.user` once with `then`.
    RUBY

    expect_correction(<<~RUBY)
      order.user.then { _1.role?(:admin) || _1.role?(:manager, scope: shop) || _1.can?(*perms, &:ok?) }
    RUBY
  end

  it "registers and corrects calls with chains in arguments" do
    expect_offense(<<~RUBY)
      a.b.eql?(c.d) || a.b.x?(c.d.e)
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `a.b` once with `then`.
    RUBY

    expect_correction(<<~RUBY)
      a.b.then { _1.eql?(c.d) || _1.x?(c.d.e) }
    RUBY
  end

  it "does not register an offense for calls with different receivers and the same arguments" do
    expect_no_offenses(<<~RUBY)
      a.b.x?(c.d) || e.f.x?(c.d)
    RUBY
  end

  it "does not register an offense for assignments" do
    expect_no_offenses(<<~RUBY)
      (a.b.c = 1) || (a.b.d = 2)
    RUBY
  end

  it "registers and corrects comparisons of a negated chain" do
    expect_offense(<<~RUBY)
      -order.total.amount < 0 || -order.total.amount > 10
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `order.total.amount` once with `then`.
    RUBY

    expect_correction(<<~RUBY)
      order.total.amount.then { -_1 < 0 || -_1 > 10 }
    RUBY
  end

  it "registers and corrects comparisons of arithmetic" do
    expect_offense(<<~RUBY)
      order.total + 1 > 0 || order.total + 1 < 10
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `order.total` once with `then`.
    RUBY

    expect_correction(<<~RUBY)
      order.total.then { _1 + 1 > 0 || _1 + 1 < 10 }
    RUBY
  end

  it "looks through parentheses and nested arithmetic" do
    expect_offense(<<~RUBY)
      (a.b.c + 1) * 2 > 0 || a.b.c.zero? || ~a.b.c ** 2 == 4
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `a.b.c` once with `then`.
    RUBY

    expect_correction(<<~RUBY)
      a.b.c.then { (_1 + 1) * 2 > 0 || _1.zero? || ~_1 ** 2 == 4 }
    RUBY
  end

  it "registers and corrects a chain on the right of arithmetic" do
    expect_offense(<<~RUBY)
      1 + order.total > 0 || 1 + order.total < 10
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `order.total` once with `then`.
    RUBY

    expect_correction(<<~RUBY)
      order.total.then { 1 + _1 > 0 || 1 + _1 < 10 }
    RUBY
  end

  it "registers and corrects a chain on either side of comparisons" do
    expect_offense(<<~RUBY)
      a.b.c > 0 || 1 < a.b.c || limit >= -a.b.c
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `a.b.c` once with `then`.
    RUBY

    expect_correction(<<~RUBY)
      a.b.c.then { _1 > 0 || 1 < _1 || limit >= -_1 }
    RUBY
  end

  it "keeps chains inside call arguments in the block" do
    expect_offense(<<~RUBY)
      a.b.c > max(x.y) || a.b.c < min(x.y)
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `a.b.c` once with `then`.
    RUBY

    expect_correction(<<~RUBY)
      a.b.c.then { _1 > max(x.y) || _1 < min(x.y) }
    RUBY
  end

  it "does not register an offense for comparisons with two chains" do
    expect_no_offenses(<<~RUBY)
      order.total > limit.max || order.total < limit.min
    RUBY
  end

  it "does not register an offense for arithmetic with two chains" do
    expect_no_offenses(<<~RUBY)
      order.total + order.fee > 0 || order.total + order.fee < 10
    RUBY
  end

  it "does not register an offense for a bare variable under arithmetic" do
    expect_no_offenses(<<~RUBY)
      -total < 0 || total + 1 > 10
    RUBY
  end

  it "registers and corrects comparisons with the chain on the right" do
    expect_offense(<<~RUBY)
      1 == order.state.code || 2 == order.state.code
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `order.state.code` once with `then`.
    RUBY

    expect_correction(<<~RUBY)
      order.state.code.then { 1 == _1 || 2 == _1 }
    RUBY
  end

  it "registers and corrects comparisons of chains with a shared prefix" do
    expect_offense(<<~RUBY)
      a.b.c == 1 || a.b.d == 2
      ^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `a.b` once with `then`.
    RUBY

    expect_correction(<<~RUBY)
      a.b.then { _1.c == 1 || _1.d == 2 }
    RUBY
  end

  it "does not register an offense for comparisons of chains without a shared prefix" do
    expect_no_offenses(<<~RUBY)
      a.b.c == 1 || x.b.c == 2
    RUBY
  end

  it "registers and corrects `=~` and `!~`" do
    expect_offense(<<~RUBY)
      a.b.name =~ /x/ || a.b.name !~ /y/
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Evaluate the repeated receiver `a.b.name` once with `then`.
    RUBY

    expect_correction(<<~RUBY)
      a.b.name.then { _1 =~ /x/ || _1 !~ /y/ }
    RUBY
  end

  it "does not register an offense for a single operand" do
    expect_no_offenses(<<~RUBY)
      order.user.admin? || order.owner?
    RUBY
  end
end
