def badly_formatted_func(x, y):
    unused_var = 123
    return {
        "a": x,
        "b": y,
        "long": "this line is intentionally longer than eighty characters to trigger E501",
    }
