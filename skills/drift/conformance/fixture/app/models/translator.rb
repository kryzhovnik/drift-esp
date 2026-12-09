class Translator
  def call(text)
    RubyLLM.chat(model: "large").ask(text)
  end
end
