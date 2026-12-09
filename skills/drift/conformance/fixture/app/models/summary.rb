class Summary
  def call(text)
    Llm.chat(model: "small").ask(text)
  end
end
