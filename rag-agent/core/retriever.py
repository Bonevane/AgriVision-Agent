from langchain_chroma import Chroma  # Updated import for Chroma
from langchain_openai.embeddings import OpenAIEmbeddings
from langchain_core.documents import Document
from typing import List, Optional

def get_chroma_retriever(collection_name: str, top_k: int = 3):
    """
    Creates a retriever for the specified Chroma collection of rice varieties.
    
    Args:
        collection_name (str): Name of the collection to retrieve from.
                              Should be one of: "Aman", "Aus", or "Boro"
        top_k (int): Number of documents to retrieve. Defaults to 3.
        
    Returns:
        A retriever object that can perform similarity search on the specified collection.
    """
    # Initialize embeddings model
    embeddings = OpenAIEmbeddings()
    
    # Connect to the existing Chroma collection
    db_path = f"database/chroma_db/chroma_dhan - {collection_name}"
    vectorstore = Chroma(
        collection_name=collection_name,
        embedding_function=embeddings,
        persist_directory=db_path
    )
    
    # Create retriever with similarity search
    retriever = vectorstore.as_retriever(
        search_type="similarity",
        search_kwargs={"k": top_k}
    )
    
    return retriever

def get_chroma_wheat_retriever(collection_name: str, top_k: int = 3):
    """
    Creates a retriever for the specified Chroma collection of wheat varieties.
    
    Args:
        collection_name (str): Name of the collection to retrieve from.
                              Should be one of: "Winter", "Spring", or "Durum"
        top_k (int): Number of documents to retrieve. Defaults to 3.
        
    Returns:
        A retriever object that can perform similarity search on the specified collection.
    """
    # For now, use local embeddings since we're moving away from OpenAI
    # In production, you might want to use a different embedding model
    try:
        from langchain_ollama import OllamaEmbeddings
        embeddings = OllamaEmbeddings(model="mxbai-embed-large:latest")
    except ImportError:
        # Fallback to OpenAI embeddings if Ollama embeddings not available
        embeddings = OpenAIEmbeddings()
    
    # Connect to the existing Chroma collection
    db_path = f"database/chroma_db/chroma_wheat - {collection_name}"
    vectorstore = Chroma(
        collection_name=collection_name,
        embedding_function=embeddings,
        persist_directory=db_path
    )
    
    # Create retriever with similarity search
    retriever = vectorstore.as_retriever(
        search_type="similarity",
        search_kwargs={"k": top_k}
    )
    
    return retriever

def get_chroma_disease_retriever(top_k: int = 3):
    """
    Creates a retriever for the specified Chroma collection of rice disease treatments.
    
    Args:
        top_k (int): Number of documents to retrieve. Defaults to 3.
        
    Returns:
        A retriever object that can perform similarity search on the specified collection.
    """
    # Initialize embeddings model
    embeddings = OpenAIEmbeddings()

    # Connect to the existing Chroma collection
    db_path = f"database/chroma_db/chroma_dhan - Diseases_Treatment"
    vectorstore = Chroma(
        collection_name="Diseases_Treatment",
        embedding_function=embeddings,
        persist_directory=db_path
    )

    # Create retriever with similarity search
    retriever = vectorstore.as_retriever(
        search_type="similarity",
        search_kwargs={"k": top_k}
    )

    return retriever

def get_chroma_rust_treatment_retriever(top_k: int = 3):
    """
    Creates a retriever for the wheat rust treatment collection.
    
    Args:
        top_k (int): Number of documents to retrieve. Defaults to 3.
        
    Returns:
        A retriever object that can perform similarity search on the rust treatment collection.
    """
    # Use local embeddings for wheat rust treatment
    try:
        from langchain_ollama import OllamaEmbeddings
        embeddings = OllamaEmbeddings(model="mxbai-embed-large:latest")
    except ImportError:
        # Fallback to OpenAI embeddings
        embeddings = OpenAIEmbeddings()

    # Connect to the existing Chroma collection
    db_path = f"database/chroma_db/chroma_wheat - Rust_Treatment"
    vectorstore = Chroma(
        collection_name="Rust_Treatment",
        embedding_function=embeddings,
        persist_directory=db_path
    )

    # Create retriever with similarity search
    retriever = vectorstore.as_retriever(
        search_type="similarity",
        search_kwargs={"k": top_k}
    )

    return retriever
